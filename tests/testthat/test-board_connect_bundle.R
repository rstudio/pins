test_that("bundle contains expected files", {
  path <- withr::local_tempdir()

  df <- data.frame(x = 1:2, y = 2:1)
  saveRDS(df, fs::path(path, "test.rds"))

  board <- list(account = "TEST", server_name = "example.com")
  metadata <- list(file = "test.rds", type = "rds")
  class(board) <- c("pins_board_connect", "pins_board")

  out <- rsc_bundle(board, "test", fs::path(path, "test.rds"), metadata, df)

  files <- fs::dir_ls(out)
  files <- files[!fs::is_dir(files)]
  expect_setequal(
    fs::path_file(files),
    c("data.txt", "dictionary.js", "index.html", "manifest.json", "pin.css", "pin.js", "theme.js", "test.rds")
  )
})

test_that("generates index files", {
  board <- list(account = "TEST", url = "http://example.com")
  class(board) <- c("pins_board_connect", "pins_board")
  df <- data.frame(x = 1:2, y = 2:1)
  metadata <- list(
    file = "test.csv",
    file_size = 2908,
    pin_hash = "77fee172a9275a62",
    type = "rds",
    title = "test: a pinned 2 x 2 data frame",
    description = "Some simple data to test with",
    urls = c("https://posit.co/", "https://www.tidyverse.org/"),
    created = "20211111T113956Z",
    api_version = "1.0",
    user = list(my_meta = "User defined metadata")
  )
  expect_snapshot_output(cat(rsc_bundle_preview_index(
    board,
    "test",
    df,
    metadata
  )))
})

test_that("generates preview data", {
  df <- data.frame(x = 1:2, y = c("a", "b"))
  expect_equal(rsc_bundle_preview_data(df), list(
    data = df,
    columns = list(
      list(name = "x", label = "x", align = "right", type = ""),
      list(name = "y", label = "y", align = "left", type = "")
    ),
    options = list(columns = list(max = 10), rows = list(min = 1, total = 2))
  ))
  empty <- list(data = list(), columns = list())
  expect_equal(rsc_bundle_preview_data(df, preview = FALSE), empty)
  expect_equal(rsc_bundle_preview_data(NULL), empty)
})


# santise -----------------------------------------------------------------

test_that("rsc_bundle_preview_data() sanitisies columns", {
  df <- data.frame(x = as.difftime(1, units = "secs"))
  preview <- rsc_bundle_preview_data(df)
  expect_equal(preview$data$x, "1 secs")
})

test_that("simple types remain as is", {
  expect_equal(sanitise_col(TRUE), TRUE)
  expect_equal(sanitise_col(1.5), 1.5)
  expect_equal(sanitise_col("x"), "x")

  expect_equal(sanitise_col(factor("a")), factor("a"))
  expect_equal(sanitise_col(as.Date("2010-01-01")), as.Date("2010-01-01"))
  expect_equal(sanitise_col(as.POSIXct("2010-01-01")), as.POSIXct("2010-01-01"))
})

test_that("other base types convert with format", {
  expect_equal(sanitise_col(as.difftime(1, units = "secs")), "1 secs")
})

test_that("unless their format method isn't designed for columns", {
  df <- data.frame(x = 1:2)
  expect_equal(sanitise_col(df), rep("No preview available", 2))
  expect_equal(sanitise_col(mean), "No preview available")
})


test_that("the preview keeps pin information and escapes content", {
  local_mocked_bindings(data_dict_check_cli = function() stop("Unexpected CLI lookup"))
  attack <- '</script><script>alert("unexpected")</script>'
  board <- structure(
    list(account = "TEST", url = "https://connect.example.com"),
    class = c("pins_board_connect", "pins_board")
  )
  metadata <- list(
    file = 'data "<tag>.csv', type = "csv", title = "Sample pin",
    description = attack, created = "20211111T113956Z",
    urls = c("https://example.com/", "javascript:alert(1)"),
    user = list(data_dict_version = "ordinary metadata")
  )
  frame <- data.frame(value = attack)
  output <- withr::local_tempdir()
  rsc_bundle_preview_create(board, "data", frame, metadata, output, TRUE)
  html <- paste(readLines(file.path(output, "index.html")), collapse = "\n")
  expect_false(grepl(attack, html, fixed = TRUE))
  expect_match(html, "&lt;script&gt;", fixed = TRUE)
  expect_match(html, 'href="#metadata"', fixed = TRUE)
  sections <- strsplit(html, '<section id="metadata"', fixed = TRUE)[[1L]]
  expect_false(grepl("Download metadata", sections[[1L]], fixed = TRUE))
  expect_match(sections[[2L]], "Download metadata", fixed = TRUE)
  expect_false(grepl("<details", html, fixed = TRUE))
  expect_match(html, "Sample pin", fixed = TRUE)
  expect_match(html, "<h2>Preview</h2>", fixed = TRUE)
  expect_match(html, '<span class="brand-name">Posit Connect Pin</span>', fixed = TRUE)
  expect_match(html, "<title>TEST/data · Posit Connect Pin</title>", fixed = TRUE)
  expect_stylesheet_urls_resolve(output)
  for (removed in preview_removed_text) {
    expect_false(grepl(removed, html, fixed = TRUE), info = removed)
  }
  expect_match(html, "data%20%22%3Ctag%3E.csv", fixed = TRUE)
  expect_match(html, "board.pin_read(&quot;TEST/data&quot;)", fixed = TRUE)
  expect_match(html, "https://example.com/", fixed = TRUE)
  expect_false(grepl('href="javascript:', html, fixed = TRUE))
  match <- regmatches(html, regexec(
    '(?s)<script data-pagedtable-source type="application/json">(.*?)</script>',
    html, perl = TRUE
  ))[[1L]]
  expect_equal(jsonlite::fromJSON(match[[2L]])$data$value, attack)
  expect_false(file.exists(file.path(output, "dictionary.html")))
  expect_true(file.exists(file.path(output, "pin.css")))
  expect_true(file.exists(file.path(output, "pin.js")))
})

test_that("the dictionary tab holds only the embedded frame", {
  local_mocked_bindings(data_dict_render = function(...) invisible(NULL))
  board <- structure(list(account = "TEST"), class = c("pins_board_connect", "pins_board"))
  metadata <- list(
    file = "data.csv", type = "csv",
    user = list(data_dict = "tables: [{name: data, columns: []}]")
  )
  output <- withr::local_tempdir()
  rsc_bundle_preview_create(board, "data", NULL, metadata, output, FALSE)
  html <- paste(readLines(file.path(output, "index.html")), collapse = "\n")
  panel <- regmatches(html, regexec(
    '(?s)<section id="dictionary"[^>]*>(.*?)</section>', html, perl = TRUE
  ))[[1L]][[2L]]
  expect_equal(
    trimws(panel),
    '<iframe class="dictionary-frame" src="dictionary.html" title="Data dictionary" loading="lazy"></iframe>'
  )
  expect_match(html, "Data dictionary</a>", fixed = TRUE)
  for (removed in preview_removed_text) {
    expect_false(grepl(removed, html, fixed = TRUE), info = removed)
  }
})

test_that("preview generation rejects payload filename collisions", {
  board <- structure(list(account = "TEST"), class = c("pins_board_connect", "pins_board"))
  output <- withr::local_tempdir()
  for (file in c("index.html", "INDEX.HTML", "pin.css", "data.txt", "manifest.json", "pagedtable-1.1", "dictionary.html")) {
    metadata <- list(file = file, type = "file")
    if (file == "dictionary.html") {
      metadata$user <- list(data_dict = "tables: [{name: data, columns: []}]")
    }
    expect_error(
      rsc_bundle_preview_create(board, "data", NULL, metadata, output, FALSE),
      "would overwrite"
    )
  }
})


test_that("render failures leave remote content unchanged", {
  calls <- character()
  local_mocked_bindings(
    data_dict_render = function(...) stop("Render failed"),
    rsc_content_find = function(...) { calls <<- c(calls, "find"); list(guid = "existing") },
    rsc_content_update = function(...) { calls <<- c(calls, "update") },
    rsc_content_create = function(...) { calls <<- c(calls, "create"); list(guid = "new") }
  )
  board <- structure(list(account = "TEST", versioned = TRUE),
    class = c("pins_board_connect", "pins_board"))
  payload <- withr::local_tempfile(fileext = ".csv")
  writeLines("id\n1", payload)
  metadata <- list(file = basename(payload), type = "csv",
    user = list(data_dict = "tables: [{name: data, columns: []}]"))
  expect_error(pin_store(board, "data", payload, metadata), "Render failed")
  expect_length(calls, 0L)
})

test_that("failed asset copies stop preview creation", {
  local_mocked_bindings(file.copy = function(...) FALSE, .package = "base")
  board <- structure(list(account = "TEST"), class = c("pins_board_connect", "pins_board"))
  output <- withr::local_tempdir()
  expect_error(rsc_bundle_preview_create(board, "data", NULL,
    list(file = "data.csv", type = "csv"), output, FALSE), "Could not copy")
  expect_false(file.exists(file.path(output, "index.html")))
})


# pins that are not tables -------------------------------------------------

test_that("pins that are not tables render files and usage without a preview", {
  tmp <- withr::local_tempdir()
  pkl <- file.path(tmp, "model.pkl")
  writeBin(as.raw(c(0x80, 0x04, 0x95, 0x00)), pkl)
  gz <- file.path(tmp, "table.csv.gz")
  con <- gzfile(gz, "wb")
  writeLines("a,b", con)
  close(con)
  one <- file.path(tmp, "one.txt")
  two <- file.path(tmp, "two.bin")
  three <- file.path(tmp, "three.csv")
  writeLines("1", one)
  writeBin(as.raw(0:3), two)
  writeLines("a,b\n1,2", three)

  cases <- list(
    lm = list(html = preview_html_write(lm(mpg ~ wt, mtcars)), files = "thing.rds", method = "pin_read"),
    rds_list = list(html = preview_html_write(list(a = 1, b = "x"), type = "rds"), files = "thing.rds", method = "pin_read"),
    numeric = list(html = preview_html_write(c(1.5, 2.5)), files = "thing.rds", method = "pin_read"),
    json = list(html = preview_html_write(list(a = 1, b = "x")), files = "thing.json", method = "pin_read"),
    pickle = list(html = preview_html_upload(pkl), files = "model.pkl", method = "pin_download"),
    gz = list(html = preview_html_upload(gz), files = "table.csv.gz", method = "pin_download"),
    multi = list(html = preview_html_upload(c(one, two, three)), files = c("one.txt", "two.bin", "three.csv"), method = "pin_download"),
    csv_upload = list(html = preview_html_upload(three), files = "three.csv", method = "pin_download")
  )
  for (case in names(cases)) {
    html <- cases[[case]]$html
    expect_false(grepl("<h2>Preview</h2>", html, fixed = TRUE), info = case)
    expect_false(grepl("data-pagedtable", html, fixed = TRUE), info = case)
    expect_false(grepl("table-wrap", html, fixed = TRUE), info = case)
    expect_match(html, '<h2 id="use-pin">Use this pin</h2>', fixed = TRUE, info = case)
    expect_match(
      html, sprintf('%s(board, &quot;TEST/thing&quot;)', cases[[case]]$method),
      fixed = TRUE, info = case
    )
    for (file in cases[[case]]$files) {
      expect_match(html, sprintf('<a class="file-link" href="%s" download><span>%s</span>', file, file),
        fixed = TRUE, info = paste(case, file))
    }
    expect_equal(
      lengths(regmatches(html, gregexpr('class="file-link"', html, fixed = TRUE))),
      length(cases[[case]]$files), info = case
    )
  }
})

test_that("a data frame pin keeps its table preview", {
  html <- preview_html_write(data.frame(a = 1:2, b = c("x", "y")), type = "csv")
  expect_match(html, "<h2>Preview</h2>", fixed = TRUE)
  expect_match(html, '<script data-pagedtable-source type="application/json">', fixed = TRUE)
  expect_match(html, '"a":1', fixed = TRUE)
})

test_that("the Python snippet is hidden for formats that Python cannot read", {
  board <- preview_board()
  show_python <- function(type) {
    metadata <- list(file = "x", type = type, created = "20211111T113956Z")
    grepl("import pins", rsc_bundle_preview_index(board, "x", NULL, metadata), fixed = TRUE)
  }
  expect_false(show_python("rds"))
  expect_false(show_python("qs"))
  expect_false(show_python("qs2"))
  expect_false(show_python(c("rds", "csv")))
  expect_false(show_python(c("csv", "qs")))
  expect_true(show_python("json"))
  expect_true(show_python("parquet"))
  expect_true(show_python("csv"))
  expect_true(show_python(c("csv", "json")))
  expect_true(show_python("file"))

  file_html <- paste(rsc_bundle_preview_index(
    board, "x", NULL, list(file = "x", type = "file", created = "20211111T113956Z")
  ), collapse = "\n")
  expect_match(file_html, 'pin_download(board, &quot;TEST/x&quot;)', fixed = TRUE)
  expect_match(file_html, 'board.pin_download(&quot;TEST/x&quot;)', fixed = TRUE)
})

test_that("an absent description renders nothing", {
  for (description in list(NULL, "")) {
    html <- preview_html_write(list(a = 1), description = description)
    expect_false(grepl('class="description"', html, fixed = TRUE))
    expect_false(grepl("NULL", html, fixed = TRUE))
    expect_false(grepl("None", html, fixed = TRUE))
  }
  html <- preview_html_write(list(a = 1), description = "Real text")
  expect_match(html, '<p class="description">Real text</p>', fixed = TRUE)
})

test_that("the page copy describes pins, not only data", {
  html <- preview_html_write(lm(mpg ~ wt, mtcars))
  expect_match(html, "<title>TEST/thing · Posit Connect Pin</title>", fixed = TRUE)
  expect_match(html, "Use this pin", fixed = TRUE)
  expect_match(html, "Files and metadata stay together in this pin.", fixed = TRUE)
  expect_false(grepl("Use this data", html, fixed = TRUE))
  expect_false(grepl("Data pin", html, fixed = TRUE))
  expect_false(grepl("Data and metadata", html, fixed = TRUE))
})

test_that("the version always renders and the hash renders only when present", {
  board <- preview_board()
  facts <- function(metadata) {
    html <- paste(rsc_bundle_preview_index(board, "x", NULL, metadata), collapse = "\n")
    regmatches(html, regexec('(?s)<dl class="facts">(.*?)</dl>', html, perl = TRUE))[[1L]][[2L]]
  }
  base <- list(file = "x", type = "file", created = "20211111T113956Z")

  with_hash <- facts(c(base, list(pin_hash = "77fee172a9275a62")))
  expect_match(with_hash, "<div><dt>Version</dt><dd>20211111T113956Z-77fee</dd></div>", fixed = TRUE)
  expect_match(with_hash, "<div><dt>Content hash</dt><dd>77fee172a9275a62</dd></div>", fixed = TRUE)

  for (hash in list(NULL, "")) {
    without_hash <- facts(c(base, list(pin_hash = hash)))
    expect_match(without_hash, "<div><dt>Version</dt><dd>20211111T113956Z</dd></div>", fixed = TRUE)
    expect_false(grepl("Content hash", without_hash, fixed = TRUE))
    expect_false(grepl("NULL", without_hash, fixed = TRUE))
    expect_false(grepl("<dd></dd>", without_hash, fixed = TRUE))
  }

  expect_match(facts(list(file = "x", type = "file")), "<div><dt>Version</dt><dd>unknown</dd></div>", fixed = TRUE)
})
