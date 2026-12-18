# Browse source of a pin

`pin_browse()` navigates you to the home of a pin, either on the
internet or on your local file system.

## Usage

``` r
pin_browse(board, name, version = NULL, local = FALSE)
```

## Arguments

- board:

  A pin board, created by
  [`board_folder()`](https://pins.rstudio.com/dev/reference/board_folder.md),
  [`board_connect()`](https://pins.rstudio.com/dev/reference/board_connect.md),
  [`board_url()`](https://pins.rstudio.com/dev/reference/board_url.md)
  or another `board_` function.

- name:

  Pin name.

- version:

  Retrieve a specific version of a pin. Use
  [`pin_versions()`](https://pins.rstudio.com/dev/reference/pin_versions.md)
  to find out which versions are available and when they were created.

- local:

  If `TRUE`, will open the local copy of the pin; otherwise will show
  you the home of the pin on the internet.

## Examples

``` r
board <- board_temp(versioned = TRUE)
board |> pin_write(1:10, "x")
#> Guessing `type = 'rds'`
#> Creating new version '20261218T213655Z-1ee8d'
#> Writing to pin 'x'
board |> pin_write(1:11, "x")
#> Guessing `type = 'rds'`
#> Creating new version '20261218T213656Z-fb931'
#> Writing to pin 'x'
board |> pin_write(1:12, "x")
#> Guessing `type = 'rds'`
#> Creating new version '20261218T213656Z-7c481'
#> Writing to pin 'x'

board |> pin_browse("x", local = TRUE)
#> ℹ Pin at </tmp/RtmplYiviS/pins-194237a41e63/x/20261218T213656Z-fb931>
```
