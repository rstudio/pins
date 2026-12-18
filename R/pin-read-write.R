#' Read and write objects to and from a board
#'
#' Use `pin_write()` to pin an object to board, and `pin_read()` to retrieve
#' it.
#'
#' `pin_write()` takes care of the details of serialising an R object to
#' disk, controlled by the `type` argument. See [pin_download()]/[pin_upload()]
#' if you want to perform the serialisation yourself and work just with files.
#'
#' @param board A pin board, created by [board_folder()], [board_connect()],
#'   [board_url()] or another `board_` function.
#' @param name Pin name.
#' @param version Retrieve a specific version of a pin. Use [pin_versions()] to
#'   find out which versions are available and when they were created.
#' @param hash Specify a hash to verify that you get exactly the dataset that
#'   you expect. You can find the hash of an existing pin by looking for
#'   `pin_hash` in [pin_meta()].
#' @param type Retrieve the pin with this specific file type. If not supplied and
#'   the pin has been stored with multiple types, one will be chosen arbitrarily.
#'   Specify the file type explicitly to avoid this.
#' @param ... Additional arguments passed on to methods for a specific board.
#' @return `pin_read()` returns an R object read from the pin;
#'   `pin_write()` returns the fully qualified name of the new pin, invisibly.
#' @export
#' @examples
#' b <- board_temp(versioned = TRUE)
#'
#' b |> pin_write(1:10, "x", description = "10 numbers")
#' b
#'
#' b |> pin_meta("x")
#' b |> pin_read("x")
#'
#' # Add a new version
#' b |> pin_write(2:11, "x")
#' b |> pin_read("x")
#'
#' # Retrieve an older version
#' b |> pin_versions("x")
#' b |> pin_read("x", version = .Last.value$version[[1]])
#' # (Normally you'd specify the version with a string, but since the
#' # version includes the date-time I can't do that in an example)
#'
#'  # Pin with multiple types
#'  b |> pin_write(1:10, "y", type = c("rds", "json"))
#'  b |> pin_read("y", type = "json")
#'  # Automatically chooses one of the available types
#'  b |> pin_read("y")
pin_read <- function(
  board,
  name,
  version = NULL,
  hash = NULL,
  type = NULL,
  ...
) {
  check_dots_used()
  check_board(board, "pin_read", "pin_get")

  meta <- pin_fetch(board, name, version = version, ...)
  check_hash(meta, hash)

  object_read(meta, type)
}

#' @param x An object (typically a data frame) to pin.
#' @param title A title for the pin; most important for shared boards so that
#'   others can understand what the pin contains. If omitted, a brief
#'   description of the contents will be automatically generated.
#' @param description A detailed description of the pin contents.
#' @param metadata A list containing additional metadata to store with the pin.
#'   When retrieving the pin, this will be stored in the `user` key, to
#'   avoid potential clashes with the metadata that pins itself uses.
#' @param type File types used to save `x` to disk. Supports a single type or a
#'   vector of types (to pin in more than one format. Each type must be one of
#'   "csv", "json", "rds", "parquet", "arrow", or "qs2". If not supplied,
#'   will use JSON for bare lists, Parquet for data frames, and RDS for
#'   everything else. Be aware that CSV and JSON are plain text formats, while
#'   RDS, Parquet, Arrow, and [qs2](https://CRAN.R-project.org/package=qs2) are
#'   binary formats.
#' @param versioned Should the pin be versioned? The default, `NULL`, will
#'   use the default for `board`
#' @param tags A character vector of tags for the pin; most important for
#'   discoverability on shared boards.
#' @param urls A character vector of URLs for more info on the pin, such as a
#'   link to a wiki or other documentation.
#' @param force_identical_write Store the pin even if the pin contents are
#'   identical to the last version (compared using the hash). The hash covers
#'   pin contents, not metadata, so set this to `TRUE` to store metadata-only
#'   changes. Defaults to `FALSE`.
#' @param data_dict Path to an authored data dictionary YAML file. By default,
#'   `pin_write()` looks for `data-dict.yaml` in the working directory, but
#'   only when `x` is a data frame. To attach a dictionary to another object,
#'   pass its path. `pin_upload()` looks in the supplied directory or next to
#'   files from a single directory. Pass `NULL` explicitly to skip discovery
#'   and publish without a dictionary.
#'   You can also supply YAML text in `metadata[["data_dict"]]`, which takes
#'   precedence over discovery. The `data_dict` metadata key is reserved for
#'   dictionary YAML, even when discovery is disabled. Omit table `source`
#'   fields in the YAML.
#'   On Connect, the dictionary appears in a tab on the preview page. Rendering
#'   requires version `0.0.3` of the `data-dict` CLI. Install the CLI with
#'   `datadict::dd_install(version = "0.0.3")`.
#' @rdname pin_read
#' @export
pin_write <- function(
  board,
  x,
  name = NULL,
  ...,
  type = NULL,
  title = NULL,
  description = NULL,
  metadata = NULL,
  versioned = NULL,
  tags = NULL,
  urls = NULL,
  force_identical_write = FALSE,
  data_dict = NULL
) {
  check_board(board, "pin_write", "pin")
  dots <- list2(...)
  if (!missing(...) && (is.null(names(dots)) || names(dots)[[1]] == "")) {
    cli::cli_abort(
      'Arguments after the dots `...` must be named, like {.code type = "json"}.'
    )
  }
  if (!is_null(type) && any("qs" %in% type)) {
    lifecycle::deprecate_stop(
      when = "1.4.2",
      what = I('The file type "qs"'),
      with = I('`type = "qs2"`'),
      details = "The qs package has been archived."
    )
  }

  if (is.null(name)) {
    name <- enexpr(x)
    if (is_symbol(name)) {
      name <- as.character(name)
      pins_inform("Using `name = '{name}'`")
    } else {
      abort("Must supply `name` when `x` is an expression")
    }
  }
  check_metadata(metadata)
  # Only data frames discover a sidecar. A supplied `data_dict` always applies.
  directory <- if (missing(data_dict) && is.data.frame(x)) getwd()
  metadata <- data_dict_metadata(metadata, data_dict, directory)
  check_character(tags, allow_null = TRUE)
  check_character(urls, allow_null = TRUE)
  if (!is_string(name)) {
    abort("`name` must be a string")
  }

  if (is.null(type)) {
    type <- guess_type(x)
    pins_inform("Guessing `type = '{type}'`")
  }

  paths <- fs::path_temp(fs::path_ext_set(
    fs::path_file(rep_along(type, name)),
    type
  ))
  for (i in seq_along(paths)) {
    object_write(x, paths[i], type = type[i], call = caller_env())
  }
  withr::defer(fs::file_delete(paths))

  meta <- standard_meta(
    paths = paths,
    type = type,
    title = title %||% default_title(name, data = x),
    description = description,
    tags = tags,
    urls = urls
  )
  meta$user <- metadata

  if (!force_identical_write) {
    old_hash <- possibly_pin_meta(board, name)$pin_hash
    if (identical(old_hash, meta$pin_hash)) {
      pins_inform(c(
        "!" = "The hash of pin {.val {name}} has not changed.",
        "*" = "Your pin will not be stored.",
        "i" = "The hash covers pin contents. Use {.code force_identical_write = TRUE} to store metadata-only changes."
      ))
      return(invisible(name))
    }
  }

  check_dots_used()
  name <- pin_store(board, name, paths, meta, versioned = versioned, x = x, ...)
  pins_inform("Writing to pin '{name}'")
  invisible(name)
}

guess_type <- function(x) {
  if (is.data.frame(x)) {
    "parquet"
  } else if (is_bare_list(x)) {
    "json"
  } else {
    "rds"
  }
}

object_write <- function(x, path, type = "rds", call) {
  type <- arg_match0(type, setdiff(object_types, "file"), error_call = call)

  switch(
    type,
    rds = write_rds(x, path),
    json = jsonlite::write_json(x, path, auto_unbox = TRUE),
    parquet = write_parquet(x, path),
    arrow = write_arrow(x, path),
    pickle = abort("'pickle' pins not supported in R"),
    joblib = abort("'joblib' pins not supported in R"),
    csv = utils::write.csv(x, path, row.names = FALSE),
    qs2 = write_qs2(x, path)
  )

  path
}

write_rds <- function(x, path) {
  saveRDS(x, path, version = 2)
  invisible(path)
}

write_rds_test <- function(x, path) {
  saveRDS(x, path, version = 2, compress = FALSE)

  old <- readBin(path, "raw", fs::file_size(path))

  # Record fixed R version number (3.5.3) to avoid spurious hash changes
  con <- file(path, open = "wb")
  writeBin(old[1:7], con)
  writeBin(as.raw(c(3, 5, 3)), con)
  writeBin(old[-(1:10)], con)
  close(con)
  invisible(path)
}

write_qs2 <- function(x, path) {
  check_installed("qs2")
  qs2::qs_save(x, path)
  invisible(path)
}

write_parquet <- function(x, path) {
  check_installed("nanoparquet")
  nanoparquet::write_parquet(x, path)
  invisible(path)
}

write_arrow <- function(x, path) {
  check_installed("arrow")
  arrow::write_feather(x, path)
  invisible(path)
}

object_types <-
  c("rds", "json", "parquet", "arrow", "pickle", "csv", "qs2", "file")

object_read <- function(meta, type, call = caller_env()) {
  path <- fs::path(meta$local$dir, meta$file)

  missing <- !fs::file_exists(path)
  if (any(missing)) {
    abort(c("Cache failure. Missing files:", path[missing]))
  }

  if (is.null(type)) {
    type <- meta$type[1]
    if (length(meta$type) > 1) {
      cli::cli_warn(c(
        "!" = "Pin {.val {meta$name}} has multiple types: {.val {meta$type}}",
        "*" = "Automatically choosing {.val {type}}",
        "*" = "To avoid this warning, specify the {.arg type} explicitly"
      ))
    }
  }

  if (meta$api_version == 1) {
    type <- arg_match0(type, object_types, error_call = call)
    type <- arg_match0(type, meta$type, error_call = call)
    path <- path |>
      purrr::detect(~ fs::path_ext(.x) == type)

    switch(
      type,
      rds = readRDS(path),
      json = jsonlite::read_json(path, simplifyVector = TRUE),
      parquet = read_parquet(path),
      arrow = read_arrow(path),
      pickle = abort("'pickle' pins not supported in R"),
      joblib = abort("'joblib' pins not supported in R"),
      csv = utils::read.csv(path),
      qs2 = read_qs2(path),
      file = cli_abort(c(
        "Cannot automatically read pin:",
        "*" = "Is your pin specified as a full path? Retrieve it with {.code pin_download()}",
        "*" = "Is your pin specified via a URL that is {.emph not} a full path, such as a Posit Connect vanity URL? Remember to include a trailing slash {.code /}"
      ))
    )
  } else {
    # used by board_connect()
    type <- arg_match0(meta$type, c("default", "files", "table"))
    path <- fs::path_dir(path[[1]])

    switch(
      type,
      default = pin_load.default(path),
      table = pin_load.table(path),
      files = pin_load.files(path)
    )
  }
}

read_qs2 <- function(path) {
  check_installed("qs2")
  qs2::qs_read(path)
}

read_parquet <- function(path) {
  check_installed("nanoparquet")
  nanoparquet::read_parquet(path)
}

read_arrow <- function(path) {
  check_installed("arrow")
  arrow::read_feather(path)
}

is_prefix <- function(prefix, string) {
  substr(string, 1, nchar(prefix)) == prefix
}

pin_hash <- function(paths) {
  if (length(paths) == 1) {
    hash_file(paths)
  } else {
    hashes <- map_chr(paths, hash_file)
    hash(hashes)
  }
}

hash_file <- function(path) {
  digest::digest(file = path, algo = "xxhash64")
}

check_board <- function(x, v1, v0, arg = caller_arg(x), call = caller_env()) {
  if (!inherits(x, "pins_board")) {
    stop_input_type(x, "a pin board", arg = arg, call = call)
  }
  if (!1 %in% x$api) {
    this_not_that(v0, v1, call = call)
  }
}

check_pin_name <- function(x, call = caller_env()) {
  if (grepl("\\\\|/", x, perl = TRUE)) {
    cli_abort(
      "{.var name} must not contain slashes",
      class = "pins_check_name",
      call = call
    )
  }
}

check_metadata <- function(x, arg = caller_arg(x), call = caller_env()) {
  if (!is.null(x) && !inherits(x, "list")) {
    stop_input_type(x, "a list", allow_null = TRUE, arg = arg, call = call)
  }
}

check_hash <- function(meta, hash, call = caller_env()) {
  if (is.null(hash)) {
    return()
  }

  pin_hash <- pin_hash(fs::path(meta$local$dir, meta$file))
  if (!is_prefix(hash, pin_hash)) {
    cli_abort(
      "Specified hash {.val {hash}} doesn't match pin hash {.val {pin_hash}}.",
      call = call
    )
  }
}
