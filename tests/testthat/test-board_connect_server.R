skip_if_not_installed("mockery")
skip_if_not_installed("rsconnect")

test_that("auth allows manual, envvar and rsconnect values", {
  expect_equal(check_auth("manual"), "manual")
  expect_equal(check_auth("envvar"), "envvar")
  expect_equal(check_auth("rsconnect"), "rsconnect")
})

test_that("auth='auto' picks appropriate method and error if none found", {
  expect_equal(check_auth(server = "x", key = "y"), "manual")

  withr::local_envvar("CONNECT_API_KEY" = "", "CONNECT_SERVER" = "")
  mockery::stub(check_auth, "rsc_rsconnect_is_configured", TRUE)
  expect_equal(check_auth(), "rsconnect")

  withr::local_envvar("CONNECT_API_KEY" = "x", "CONNECT_SERVER" = "x")
  expect_equal(check_auth(), "envvar")

  withr::local_envvar("CONNECT_API_KEY" = "", "CONNECT_SERVER" = "")
  mockery::stub(check_auth, "rsc_rsconnect_is_configured", FALSE)
  expect_snapshot(check_auth(), error = TRUE)
})


# rsc_server_rsconnect ----------------------------------------------------

test_that("delivers useful messages if can't find RSC account", {
  mockery::stub(rsc_server_rsconnect, "rsconnect::accounts", NULL)
  expect_snapshot(rsc_server_rsconnect(), error = TRUE)

  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::accounts",
    data.frame(server = c("a", "b"), account = c("h", "g"))
  )
  expect_snapshot(rsc_server_rsconnect(), error = TRUE)
})

test_that("works with API key accounts (#910)", {
  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::accounts",
    data.frame(name = "h", server = "a")
  )
  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::serverInfo",
    list(url = "http://example.com/__api__")
  )
  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::accountInfo",
    list(
      name = "h",
      server = "a",
      apiKey = structure("SECRET", class = "rsconnect_secret")
    )
  )

  server <- rsc_server_rsconnect()
  expect_equal(server$url, "http://example.com")
  expect_s3_class(server$auth, "pins_hidden")
  expect_true(is.character(server$auth))

  auth <- rsc_auth(server, "/", "GET", NULL)
  expect_equal(auth$headers[["Authorization"]], "Key SECRET")
})

test_that("works with token accounts", {
  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::accounts",
    data.frame(name = "h", server = "a")
  )
  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::serverInfo",
    list(url = "http://example.com/__api__")
  )
  mockery::stub(
    rsc_server_rsconnect,
    "rsconnect::accountInfo",
    list(name = "h", server = "a", token = "TOKEN", private_key = "KEY")
  )

  server <- rsc_server_rsconnect()
  expect_type(server$auth, "list")
  expect_equal(server$auth$token, "TOKEN")
  expect_s3_class(server$auth$private_key, "pins_hidden")
})


# rsc_server_envvar -------------------------------------------------------

test_that("server url is normalised", {
  ref <- "http://example.com/test"
  expect_equal(rsc_server_manual("http://example.com/test", "")$url, ref)
  expect_equal(rsc_server_manual("http://example.com/test/", "")$url, ref)
  expect_equal(
    rsc_server_manual("http://example.com/test/__api__", "")$url,
    ref
  )
  expect_equal(
    rsc_server_manual("http://example.com/test/__api__/", "")$url,
    ref
  )
})

test_that("auth is hidden", {
  server <- rsc_server_manual("http://example.com", "SECRET")
  expect_output(print(server$auth), "^<hidden>$")
  printed <- capture.output(str(list(1, server$auth, 2)))
  expect_match(printed[[3]], "^ +\\$ : +<hidden>$")
  expect_false(any(grepl("SECRET", printed, fixed = TRUE)))
})

test_that("clearly errors if env vars missing", {
  withr::local_envvar("CONNECT_API_KEY" = NA, "CONNECT_SERVER" = NA)
  expect_snapshot(rsc_server("envvar"), error = TRUE)
  withr::local_envvar("CONNECT_API_KEY" = NA, "CONNECT_SERVER" = 1)
  expect_snapshot(rsc_server("envvar"), error = TRUE)
  expect_snapshot(rsc_server("envvar", server = "", key = ""), error = TRUE)
})
