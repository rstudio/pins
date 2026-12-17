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
