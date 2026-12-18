# Text that the Connect preview page must not contain.
preview_removed_text <- c(
  "Data preview", "Pin API", "Published from", "Shared data",
  "Open data dictionary", "Open full page", "Explore column definitions", "Files from this published version",
  'class="badge"'
)

# Every url(...) in the bundled pin.css must be a non-empty file in the bundle.
expect_stylesheet_urls_resolve <- function(bundle) {
  css <- paste(readLines(file.path(bundle, "pin.css")), collapse = "\n")
  urls <- regmatches(css, gregexpr("url\\(\\s*[\"']?[^\"')]+", css, perl = TRUE))[[1L]]
  urls <- sub("^url\\(\\s*[\"']?", "", urls)
  expect_true(all(c("fonts/open-sans-latin.woff2", "fonts/source-code-pro-latin.woff2") %in% urls))
  for (url in urls) {
    path <- file.path(bundle, url)
    expect_true(file.exists(path) && file.size(path) > 0, info = url)
  }
  expect_gt(file.size(file.path(bundle, "fonts", "OFL.txt")), 0)
}

preview_board <- function() {
  structure(
    list(account = "TEST", url = "https://connect.example.com"),
    class = c("pins_board_connect", "pins_board")
  )
}

# Render the Connect index page for a pin made by pin_write().
preview_html_write <- function(x, type = guess_type(x), description = NULL) {
  directory <- withr::local_tempdir(.local_envir = parent.frame())
  paths <- file.path(directory, paste0("thing.", type))
  for (i in seq_along(paths)) {
    object_write(x, paths[i], type = type[i], call = NULL)
  }
  metadata <- standard_meta(paths, type, title = "Thing", description = description)
  paste(rsc_bundle_preview_index(preview_board(), "thing", x, metadata), collapse = "\n")
}

# Render the Connect index page for a pin made by pin_upload().
preview_html_upload <- function(paths) {
  metadata <- standard_meta(paths, "file", title = "Thing")
  paste(rsc_bundle_preview_index(preview_board(), "thing", NULL, metadata), collapse = "\n")
}
