dictionary <- paste0(
  "$version: 0.1.0\n$learn_more: https://data-dict.tidyverse.org/\n",
  "tables:\n  - name: data\n    columns:\n",
  "      - name: id\n        type: number(id)\n        examples: [1, 2]\n"
)

data_dict_cli_or_skip <- function() {
  error <- tryCatch(data_dict_check_cli(), error = identity)
  if (is.null(error)) {
    return(invisible(NULL))
  }
  if (identical(Sys.getenv("PINS_REQUIRE_DATA_DICT_CLI"), "1")) {
    stop(error)
  }
  testthat::skip("Optional data-dict CLI not installed")
}

test_that("authored metadata roundtrips without a CLI", {
  local_mocked_bindings(data_dict_check_cli = function() stop("Unexpected CLI lookup"))
  path <- withr::local_tempfile(fileext = ".yaml")
  writeBin(charToRaw(dictionary), path)
  expect_equal(data_dict_metadata(NULL, path, NULL)[["data_dict"]], dictionary)
  metadata <- list(owner = "example", data_dict_version = "v1")
  ui_loud()
  board <- board_temp()
  frame <- data.frame(id = 1:2)
  pin_write(board, frame, "data", type = "csv", metadata = metadata, data_dict = path)
  expect_equal(metadata, list(owner = "example", data_dict_version = "v1"))
  expect_equal(pin_meta(board, "data")$user, list(
    owner = "example",
    data_dict_version = "v1",
    data_dict = sub("\n$", "", dictionary)
  ))
  pin_write(board, frame, "ordinary-version", type = "csv", metadata = list(data_dict_version = "v1"))
  expect_equal(pin_meta(board, "ordinary-version")$user, list(data_dict_version = "v1"))
  expect_equal(pin_read(board, "data"), frame)
  expect_message(
    pin_write(board, frame, "data", type = "csv", metadata = list(data_dict = paste0(dictionary, "# edit\n"))),
    "force_identical_write = TRUE"
  )
  expect_equal(pin_meta(board, "data")$user[["data_dict"]], sub("\n$", "", dictionary))
})

test_that("metadata-only dictionary updates can be forced", {
  version <- 0L
  local_mocked_bindings(
    data_dict_check_cli = function() stop("Unexpected CLI lookup"),
    version_name = function(metadata) {
      version <<- version + 1L
      c("20130104T050607Z-xxxxx", "20130204T050607Z-yyyyy")[[version]]
    }
  )
  ui_loud()
  board <- board_temp()
  frame <- data.frame(id = 1:2)
  pin_write(board, frame, "data", type = "csv", metadata = list(data_dict = dictionary), versioned = FALSE)
  edited <- sub("integer", "string", dictionary)

  expect_message(
    pin_write(board, frame, "data", type = "csv", metadata = list(data_dict = edited), versioned = FALSE),
    "force_identical_write = TRUE"
  )
  expect_equal(pin_meta(board, "data")$user[["data_dict"]], sub("\n$", "", dictionary))
  expect_message(
    pin_write(
      board, frame, "data", type = "csv",
      metadata = list(data_dict = edited), force_identical_write = TRUE, versioned = FALSE
    ),
    "Writing to pin"
  )
  expect_equal(pin_meta(board, "data")$user[["data_dict"]], sub("\n$", "", edited))
})

test_that("invalid options, conflicts and unsafe sources are rejected", {
  expect_error(data_dict_metadata(NULL, FALSE, NULL), "must be NULL or a YAML file path")
  expect_error(data_dict_metadata(list(data_dict = dictionary), TRUE, NULL), "not both")
  expect_error(data_dict_metadata(list(data_dict = "tables: [oops]"), NULL, NULL), "table mappings")
  expect_error(data_dict_metadata(list(data_dict = "tables: []"), NULL, NULL), "table mappings")
  expect_error(data_dict_metadata(list(data_dict = "tables: {foo: {name: foo}}"), NULL, NULL), "table mappings")
  expect_error(data_dict_metadata(list(data_dict = "[broken"), NULL, NULL), "Invalid data dictionary")
  source <- 'template: &table {name: data, source: {parquet: /secret/data.parquet}}\ntables: [*table]'
  expect_error(data_dict_metadata(list(data_dict = source), NULL, NULL), "omit table source")
  expect_error(data_dict_metadata(NULL, TRUE), "must be NULL or a YAML file path")
})

test_that("dictionary file errors name the path and public call", {
  board <- board_temp()
  directory <- withr::local_tempdir()
  missing <- file.path(directory, "missing.yaml")
  missing_error <- tryCatch(pin_write(board, 1, "data", data_dict = missing), error = identity)
  expect_s3_class(missing_error, "error")
  expect_identical(conditionCall(missing_error)[[1]], quote(pin_write))
  expect_match(conditionMessage(missing_error), "does not exist or is not a file")
  expect_match(conditionMessage(missing_error), fs::path_expand(missing), fixed = TRUE)

  invalid <- file.path(directory, "invalid-utf8.yaml")
  writeBin(c(charToRaw(dictionary), as.raw(0xff)), invalid)
  utf8_error <- tryCatch(pin_upload(board, invalid, "data", data_dict = invalid), error = identity)
  expect_s3_class(utf8_error, "error")
  expect_identical(conditionCall(utf8_error)[[1]], quote(pin_upload))
  expect_match(conditionMessage(utf8_error), "valid UTF-8")
  expect_match(conditionMessage(utf8_error), fs::path_expand(invalid), fixed = TRUE)
})

test_that("rendering preserves an existing entrypoint", {
  path <- withr::local_tempdir()
  writeLines("publisher's original", file.path(path, "index.html"))
  expect_error(data_dict_render(dictionary, path), "overwrite.*index.html")
  expect_equal(readLines(file.path(path, "index.html")), "publisher's original")
})

test_that("only the supported CLI release can render dictionaries", {
  skip_if_not_installed("datadict")
  version <- c("launcher message", "data-dict 0.0.3")
  local_mocked_bindings(dd_run = function(args, ...) {
    if (identical(args, "--version")) list(output = version) else args
  }, .package = "datadict")
  expect_equal(data_dict_run("render"), "render")
  for (version in c("data-dict 0.0.4", "data-dict 0.0.3.dev1", "unknown")) {
    expect_error(data_dict_run("render"), "Unsupported data-dict CLI version")
  }
})

test_that("render adds a source only for one Parquet file and one table", {
  rendered <- NULL
  local_mocked_bindings(data_dict_run = function(args) {
    rendered <<- yaml::read_yaml(args[[2L]])
    writeLines("<html><head></head><body>rendered</body></html>", args[[4L]])
  })

  uppercase <- withr::local_tempdir()
  output <- data_dict_render(dictionary, uppercase, "data.PARQUET", filename = "dictionary.html")
  expect_equal(output, file.path(uppercase, "dictionary.html"))
  expect_equal(rendered[["tables"]][[1L]][["source"]][["parquet"]], "data.PARQUET")

  multiple_files <- withr::local_tempdir()
  data_dict_render(dictionary, multiple_files, c("first.parquet", "second.parquet"))
  expect_false("source" %in% names(rendered[["tables"]][[1L]]))

  multiple_tables <- paste0(
    dictionary,
    "  - name: other\n    columns:\n      - name: value\n        type: string\n"
  )
  multiple_tables_dir <- withr::local_tempdir()
  data_dict_render(multiple_tables, multiple_tables_dir, "data.parquet")
  expect_true(all(vapply(rendered[["tables"]], function(table) {
    !"source" %in% names(table)
  }, logical(1))))
})

test_that("real CLI renders authored YAML in the Connect entrypoint", {
  data_dict_cli_or_skip()
  board <- board_temp()
  frame <- data.frame(id = 1:2)
  withr::local_dir(withr::local_tempdir())
  writeBin(charToRaw(dictionary), "data-dict.yaml")
  pin_write(board, frame, "data", type = "csv")
  metadata <- pin_meta(board, "data")
  document <- yaml::yaml.load(metadata$user[["data_dict"]])
  expect_equal(vapply(document[["tables"]][[1L]][["columns"]], `[[`, character(1), "name"), "id")
  expect_false("source" %in% names(document[["tables"]][[1L]]))
  expect_equal(pin_read(board, "data"), frame)
  paths <- pin_download(board, "data")
  metadata$local <- metadata$version <- NULL
  metadata$created <- as_8601_compact(metadata$created)
  connect <- structure(list(account = "TEST", url = "https://example.com"),
                       class = c("pins_board_connect", "pins_board"))
  output <- withr::local_tempdir()
  rsc_bundle(connect, "data", paths, metadata, frame, bundle_path = output)
  index <- paste(readLines(file.path(output, "index.html")), collapse = "\n")
  dictionary_html <- paste(readLines(file.path(output, "dictionary.html")), collapse = "\n")
  expect_match(index, "dictionary.html")
  expect_match(index, '<iframe class="dictionary-frame" src="dictionary.html"', fixed = TRUE)
  expect_match(index, "Data dictionary", fixed = TRUE)
  for (removed in preview_removed_text) {
    expect_false(grepl(removed, index, fixed = TRUE), info = removed)
  }
  expect_match(dictionary_html, "Data dictionary")
  expect_match(dictionary_html, '<script src="theme.js"></script>', fixed = TRUE)
  expect_match(dictionary_html, "#theme-toggle{display:none}", fixed = TRUE)
  expect_equal(yaml::read_yaml(file.path(output, "data.txt"))$user, metadata$user)
  expect_false(is.na(read_meta(output)$created))
  expect_equal(utils::read.csv(file.path(output, basename(paths))), frame)
  expect_equal(jsonlite::read_json(file.path(output, "manifest.json"))$metadata$primary_html, "index.html")
  failed <- withr::local_tempdir()
  expect_error(data_dict_render(sub("number(id)", "not-a-data-dict-type", dictionary, fixed = TRUE), failed), "data-dict failed")
  expect_false(file.exists(file.path(failed, "index.html")))
})

test_that("Connect directory uploads preserve the sidecar and embed Parquet profiles", {
  data_dict_cli_or_skip()
  frame <- data.frame(id = 1:3, value = c(10, NA_real_, 30), group = c("a", "b", "a"))
  board <- board_temp()
  directory <- withr::local_tempdir()
  authored <- file.path(directory, "data-dict.yaml")
  writeLines(c(
    "$version: 0.1.0", "tables:", "  - name: data", "    columns:",
    "      - {name: id, type: 'number(id)', examples: [1], constraints: [primary_key]}",
    "      - {name: value, type: number, examples: [10]}",
    "      - {name: group, type: string, examples: [a]}"
  ), authored)
  nanoparquet::write_parquet(frame, file.path(directory, "data.parquet"))
  pin_upload(board, directory, "data")
  metadata <- pin_meta(board, "data")
  metadata$local <- metadata$version <- NULL
  metadata$created <- as_8601_compact(metadata$created)
  paths <- pin_download(board, "data")
  connect <- structure(list(account = "TEST", url = "https://example.com"),
                       class = c("pins_board_connect", "pins_board"))
  output <- withr::local_tempdir()
  rsc_bundle(connect, "data", paths, metadata, bundle_path = output)
  html <- paste(readLines(file.path(output, "dictionary.html")), collapse = "\n")
  match <- regmatches(html, regexec('(?s)<script[^>]*id="dict"[^>]*>(.*?)</script>', html, perl = TRUE))[[1L]]
  table <- jsonlite::fromJSON(match[[2L]], simplifyVector = FALSE)$tables[[1L]]
  profiles <- setNames(lapply(table$columns, `[[`, "profile"), vapply(table$columns, `[[`, character(1), "name"))
  expect_equal(table$rows, 3)
  expect_equal(table$source$parquet, "data.parquet")
  expect_setequal(as.character(metadata$file), c("data.parquet", "data-dict.yaml"))
  expect_equal(profiles$id$distinct$count, 3)
  expect_equal(table$columns[[1L]]$examples, list(1))
  expect_true("primary_key" %in% unlist(table$columns[[1L]]$constraints))
  expect_equal(profiles$value$missing, 1)
  expect_equal(profiles$value$range, list(min = 10, max = 30))
  expect_equal(sum(vapply(profiles$value$histogram$bins, `[[`, numeric(1), "count")), 2)
  expect_equal(profiles$group$common_values$values, list(list(value = "a", count = 2), list(value = "b", count = 1)))
  expect_equal(yaml::read_yaml(file.path(output, "data.txt"))$user, metadata$user)
  expect_false("source" %in% names(yaml::yaml.load(metadata$user[["data_dict"]])[["tables"]][[1L]]))
  expect_setequal(list.files(output), c(
    "index.html", "dictionary.html", "dictionary.js", "data.txt", "manifest.json",
    "fonts", "highlight.js-9.15.9", "pagedtable-1.1", "pin.css", "pin.js", "theme.js",
    as.character(metadata$file)
  ))
  expect_false(grepl(output, html, fixed = TRUE))
  expect_equal(as.data.frame(nanoparquet::read_parquet(file.path(output, "data.parquet"))), frame)
})

test_that("failed renders remove partial HTML and temporary YAML", {
  local_mocked_bindings(data_dict_run = function(args) {
    writeLines("partial output", args[[4L]])
    stop("Render failed")
  })
  output <- withr::local_tempdir()
  expect_error(data_dict_render(dictionary, output, filename = "dictionary.html"), "Render failed")
  expect_length(list.files(output), 0L)
})

test_that("render preserves a pre-existing dangling output symlink", {
  skip_on_os("windows")
  output <- withr::local_tempdir()
  html <- file.path(output, "dictionary.html")
  fs::link_create(file.path(output, "missing.html"), html)
  expect_error(data_dict_render(dictionary, output, filename = "dictionary.html"), "overwrite")
  expect_true(fs::link_exists(html))
})

test_that("pin_write discovers authored YAML and supports overrides", {
  withr::local_dir(withr::local_tempdir())
  writeBin(charToRaw(dictionary), "data-dict.yaml")
  authored <- paste0(dictionary, "# override")
  writeBin(charToRaw(authored), "authored.yaml")
  board <- board_temp()
  frame <- data.frame(id = 1:2)
  pin_write(board, frame, "discovered", type = "csv")
  pin_write(board, frame, "explicit", type = "csv", data_dict = "authored.yaml")
  pin_write(board, frame, "metadata", type = "csv", metadata = list(data_dict = authored))
  pin_write(board, frame, "disabled", type = "csv", data_dict = NULL)

  expect_equal(pin_meta(board, "discovered")$user[["data_dict"]], sub("\n$", "", dictionary))
  expect_equal(pin_meta(board, "explicit")$user[["data_dict"]], authored)
  expect_equal(pin_meta(board, "metadata")$user[["data_dict"]], authored)
  expect_null(pin_meta(board, "disabled")$user[["data_dict"]])

  writeLines("tables: [oops]", "data-dict.yaml")
  expect_error(pin_write(board, frame, "invalid", type = "csv"), "table mappings")
})

test_that("pin_upload discovers dictionaries from the supplied paths", {
  withr::local_dir(withr::local_tempdir())
  dir.create("project")
  dir.create("project/nested")
  dir.create("other")
  writeLines("tables: [oops]", "data-dict.yaml")
  writeBin(charToRaw(dictionary), "project/data-dict.yaml")
  writeLines("a", "project/first.txt")
  writeLines("b", "project/second.txt")
  writeLines("c", "project/nested/third.txt")
  writeLines("d", "other/fourth.txt")
  board <- board_temp()
  pin_upload(board, "project", "directory")
  pin_upload(board, c("project/first.txt", "project/second.txt"), "siblings")
  pin_upload(board, c("project/first.txt", "other/fourth.txt"), "unrelated")
  pin_upload(board, "project/first.txt", "disabled", data_dict = NULL)

  expected <- sub("\n$", "", dictionary)
  expect_equal(pin_meta(board, "directory")$user[["data_dict"]], expected)
  expect_equal(pin_meta(board, "siblings")$user[["data_dict"]], expected)
  expect_null(pin_meta(board, "unrelated")$user[["data_dict"]])
  expect_null(pin_meta(board, "disabled")$user[["data_dict"]])
  expect_setequal(basename(pin_download(board, "directory")),
    c("data-dict.yaml", "first.txt", "second.txt", "third.txt"))
})

# non-data-frame pins ------------------------------------------------------

opt_out <- "To publish without a data dictionary, use `data_dict = NULL`."
metadata_hint <- "Remove `metadata$data_dict` or fix its YAML."

test_that("pin_write ignores a working-directory sidecar for other objects", {
  local_mocked_bindings(
    data_dict_check_cli = function() stop("Unexpected CLI lookup"),
    data_dict_run = function(args) stop("Unexpected CLI run")
  )
  withr::local_dir(withr::local_tempdir())
  writeBin(charToRaw(dictionary), "data-dict.yaml")
  board <- board_temp()
  pin_write(board, lm(mpg ~ wt, mtcars), "model")
  pin_write(board, list(a = 1), "list")
  pin_write(board, 1:3, "vector")
  for (name in c("model", "list", "vector")) {
    meta <- pin_meta(board, name)
    expect_null(meta$user[["data_dict"]], info = name)
    html <- paste(rsc_bundle_preview_index(preview_board(), name, NULL, meta), collapse = "\n")
    expect_false(grepl("data-pin-view=\"dictionary\"", html, fixed = TRUE), info = name)
    expect_false(grepl("dictionary.html", html, fixed = TRUE), info = name)
  }
})

test_that("an invalid working-directory sidecar does not affect other objects", {
  withr::local_dir(withr::local_tempdir())
  writeLines("tables: [oops]", "data-dict.yaml")
  board <- board_temp()
  expect_no_error(pin_write(board, list(a = 1), "list"))
  expect_no_error(pin_write(board, lm(mpg ~ wt, mtcars), "model"))
  expect_null(pin_meta(board, "list")$user[["data_dict"]])
  expect_error(pin_write(board, data.frame(id = 1), "frame", type = "csv"), "table mappings")
})

test_that("a data frame still discovers the sidecar", {
  withr::local_dir(withr::local_tempdir())
  writeBin(charToRaw(dictionary), "data-dict.yaml")
  board <- board_temp()
  pin_write(board, data.frame(id = 1:2), "frame", type = "csv")
  expect_equal(pin_meta(board, "frame")$user[["data_dict"]], sub("\n$", "", dictionary))
})

test_that("an explicit path attaches a dictionary to any object", {
  withr::local_dir(withr::local_tempdir())
  authored <- paste0(dictionary, "# override")
  writeBin(charToRaw(authored), "authored.yaml")
  board <- board_temp()
  pin_write(board, list(id = 1), "list", data_dict = "authored.yaml")
  pin_write(board, lm(mpg ~ wt, mtcars), "model", data_dict = "authored.yaml")
  expect_equal(pin_meta(board, "list")$user[["data_dict"]], authored)
  expect_equal(pin_meta(board, "model")$user[["data_dict"]], authored)
  expect_error(
    pin_write(board, list(id = 1), "bad", data_dict = "missing.yaml"),
    "does not exist"
  )
  writeLines("tables: [oops]", "bad.yaml")
  expect_error(pin_write(board, list(id = 1), "bad", data_dict = "bad.yaml"), "table mappings")
})

test_that("each invalid dictionary error gives the hint for its source", {
  directory <- withr::local_tempdir()
  write_yaml_file <- function(name, text) {
    path <- file.path(directory, name)
    writeBin(charToRaw(text), path)
    path
  }
  source <- "tables: [{name: data, source: {parquet: x}}]"
  not_utf8 <- file.path(directory, "not-utf8.yaml")
  writeBin(c(charToRaw(dictionary), as.raw(0xff)), not_utf8)
  from_file <- list(
    wrong_type_false = FALSE,
    wrong_type_true = TRUE,
    missing = file.path(directory, "missing.yaml"),
    not_utf8 = not_utf8,
    broken = write_yaml_file("broken.yaml", "[broken"),
    no_tables = write_yaml_file("empty.yaml", "tables: []"),
    source = write_yaml_file("source.yaml", source)
  )
  for (case in names(from_file)) {
    message <- tryCatch(
      conditionMessage(data_dict_metadata(NULL, from_file[[case]], NULL)),
      error = conditionMessage
    )
    expect_match(message, opt_out, fixed = TRUE, info = case)
    expect_false(grepl("metadata$data_dict", message, fixed = TRUE), info = case)
    expect_false(grepl("The YAML came from", message, fixed = TRUE), info = case)
  }

  from_metadata <- list(
    not_text = 1,
    broken = "[broken",
    no_tables = "tables: [oops]",
    source = source
  )
  for (case in names(from_metadata)) {
    message <- tryCatch(
      conditionMessage(data_dict_metadata(list(data_dict = from_metadata[[case]]), NULL, NULL)),
      error = conditionMessage
    )
    expect_match(message, metadata_hint, fixed = TRUE, info = case)
    expect_false(grepl("data_dict = NULL", message, fixed = TRUE), info = case)
    expect_false(grepl("The YAML came from", message, fixed = TRUE), info = case)
  }

  conflict <- tryCatch(
    data_dict_metadata(list(data_dict = dictionary), TRUE, NULL),
    error = conditionMessage
  )
  expect_match(conflict, "not both", fixed = TRUE)
  expect_false(grepl("data_dict = NULL", conflict, fixed = TRUE))
  expect_false(grepl("Remove", conflict, fixed = TRUE))

  expect_error(
    pin_write(board_temp(), list(id = 1), "bad", data_dict = "missing.yaml"),
    opt_out, fixed = TRUE
  )
})

test_that("an invalid discovered sidecar is named in the error", {
  withr::local_dir(withr::local_tempdir())
  writeLines("tables: [oops]", "data-dict.yaml")
  sidecar <- fs::path_expand(file.path(getwd(), "data-dict.yaml"))
  error <- tryCatch(
    pin_write(board_temp(), data.frame(id = 1), "frame", type = "csv"),
    error = identity
  )
  expect_match(conditionMessage(error), "table mappings", fixed = TRUE)
  expect_match(conditionMessage(error), "The YAML came from", fixed = TRUE)
  expect_match(conditionMessage(error), sidecar, fixed = TRUE)
  expect_match(conditionMessage(error), opt_out, fixed = TRUE)
  expect_identical(conditionCall(error)[[1]], quote(pin_write))
})
