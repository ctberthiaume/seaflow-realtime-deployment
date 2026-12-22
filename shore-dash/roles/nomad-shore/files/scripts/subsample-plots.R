library(arrow)
library(dplyr)
library(tidyverse)
library(popcycle)

script_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))))

dated_msg <- function(...) {
  message(format(Sys.time(), "%Y-%m-%d %H:%M:%OS3"), ": ", ...)
}

add_filter_ids <- function(df, filter_plan = NULL, filter_id = NULL) {
  # Add a "filter_id" column to df
  if (!is.null(filter_id)) {
    df$filter_id <- filter_id
  } else {
    # Consult the filter_plan table to add filter_id by date
    if (is.null(filter_plan)) {
      stop("filter_plan must be provided if filter_id is not provided")
    }
    if (nrow(filter_plan) == 0) {
      stop("filter_plan table is empty")
    }
    if (nrow(filter_plan) > 1) {
      for (i in seq(1, nrow(filter_plan) - 1)) {
        inrange <- (df$date >= filter_plan[i, ][["start_date"]]) & (df$date < filter_plan[i + 1, ][["start_date"]])
        df[inrange, "filter_id"] <- filter_plan[i, ][["filter_id"]]
      }
    }
    i <- nrow(filter_plan)
    inrange <- df$date >= filter_plan[i, ][["start_date"]]
    df[inrange, "filter_id"] <- filter_plan[i, ][["filter_id"]]
  }
  df
}

get_filter_params_by_id <- function(filter_id, filter_table) {
  result <- filter_table %>%
    filter(.data[["id"]] == .env[["filter_id"]]) %>%
    arrange(.data[["quantile"]])
  if (nrow(result) == 0) {
    stop("no filter parameters found for ", filter_id)
  }
  # DB column names have underscores due to sqlite column naming restrictions.
  # To get this dataframe to match filter parameter column names used
  # elsewhere in this code base and to match R variable naming style
  # conventions, switch "_" for "." in all column names.
  names(result) <- unlist(lapply(names(result), function(n) {
    gsub("_", ".", n, fixed = T)
  }))
  result
}

add_gating_ids <- function(df, gating_plan = NULL, gating_id = NULL) {
  # Add a "gating_id" column to df
  if (!is.null(gating_id)) {
    df$gating_id <- gating_id
  } else {
    if (is.null(gating_plan)) {
      stop("gating_plan must be provided if gating_id is not provided")
    }
    if (nrow(gating_plan) == 0) {
      stop("gating_plan table is empty")
    }
    if (nrow(gating_plan) > 1) {
      for (i in seq(1, nrow(gating_plan) - 1)) {
        inrange <- (df$date >= gating_plan[i, ][["start_date"]]) & (df$date < gating_plan[i + 1, ][["start_date"]])
        df[inrange, "gating_id"] <- gating_plan[i, ][["gating_id"]]
      }
    }
    i <- nrow(gating_plan)
    inrange <- df$date >= gating_plan[i, ][["start_date"]]
    df[inrange, "gating_id"] <- gating_plan[i, ][["gating_id"]]
  }
  df
}

#' Get filter parameters matching date or NULL if no params are found within
#' the date range.
get_filter_params <- function(filter_table, filter_plan, dt) {
  filter_id <- add_filter_ids(tibble::tibble(date = dt), filter_plan)
  filter_params <- tryCatch(
    get_filter_params_by_id(filter_id$filter_id[1], filter_table),
    error = function(e) {
      message(e)
      NULL
    }
  )
  list(id=filter_id$filter_id[1], filter_params=filter_params)
}

get_poly_log_by_gating_id_pop <- function(poly_table, gating_id, popname) {
  poly.log <- list()
  pop.poly <- poly_table %>%
    filter(gating_id == .env[["gating_id"]], pop == .env[["popname"]]) %>%
    arrange(point_order)

  # Remove unused channel columns
  for (c in popcycle:::EVT.HEADER[5:length(popcycle:::EVT.HEADER)]) {
    if (c %in% colnames(pop.poly)) {
      if (all(is.na(pop.poly[, c]))) {
        pop.poly[, c] <- NULL
      }
    }
  }
  # Remove unnecessary columns for gating
  pop.poly[, "pop"] <- NULL
  pop.poly[, "gating_id"] <- NULL
  pop.poly[, "point_order"] <- NULL
  poly.log <- as.matrix(pop.poly)

  poly.log
}

get_gating_params_by_id <- function(gating_id, gating_table, poly_table) {
  gating_table <- gating_table %>%
    filter(id == gating_id) %>%
    arrange(pop_order)
  if (nrow(gating_table) == 0) {
    stop(paste0("No entry found in gating table for ", gating_id))
  }

  gates.log <- list()

  for (i in seq(nrow(gating_table))) {
    r <- gating_table[i, ]
    if (r$method == "manual") {
      poly.log <- get_poly_log_by_gating_id_pop(poly_table, gating_id, r$pop)
      gates.log[[r$pop]] <- list(method = r$method, poly = poly.log)
    } else if (r$method == "auto") {
      gates.log[[r$pop]] <- list(
        method = r$method,
        x = r$channel1,
        y = r$channel2,
        position = c(r$position1 == 1, r$position2 == 1), # coerce to boolean from 1,0 integer stored in db
        gates = c(r$gate1, r$gate2),
        scale = r$scale,
        min.pe = r$minpe
      )
    } else {
      stop(paste0("unrecognized classification method ", r$method))
    }
  }

  answer <- list(id = gating_table[1, "id"], gates.log = gates.log)
  answer
}

#' Get gating parameters matching date or NULL if no params are found within
#' the date range.
get_gating_params <- function(gating_table, poly_table, plan_table, dt) {
  gating_id <- add_gating_ids(tibble::tibble(date = dt), plan_table)
  gates <- tryCatch(
    get_gating_params_by_id(gating_id$gating_id[1], gating_table, poly_table),
    error = function(e) {
      message(e)
      NULL
    }
  )
  if (is.null(gates)) {
    return(NULL)
  }

  list(id=gating_id$gating_id[1], gates.log=gates$gates.log)
}

plot_opp <- function(opp, title_text) {
  par(mfrow = c(1, 3))
  plot_cyt(opp, para.x = "fsc_small", para.y = "chl_small")
  plot_cyt(opp, para.x = "fsc_small", para.y = "pe")
  title(title_text)
  plot_cyt(opp, para.x = "chl_small", para.y = "pe")
}

plot_vct <- function(evt, beads, opp, ref_filter_params, gates_log, inst, quantile_) {
  # message("ref_filter_params in plot_vct")
  # message(paste(capture.output(ref_filter_params), collapse = "\n"))
  # message("gate_log in plot_vct")
  # message(paste(capture.output(gates_log), collapse = "\n"))
  # message("evt")
  # message(paste(capture.output(evt), collapse = "\n"))
  # message("opp")
  # message(paste(capture.output(opp), collapse = "\n"))

  # Make sure we're only dealing with one quantile
  ref_filter_params <- ref_filter_params %>% filter(quantile == quantile_)
  opp <- opp %>% filter(.data[[paste0("q", quantile_)]])

  # plot limits for transformed SeaFlow data
  lim2 <- c(1, 10^3.5)

  # classify opp
  opp <- classify_opp(opp, gates_log)

  # Remove file column to disable any facet plot layouts
  opp$file <- NULL

  # Plot gates, making sure to only add each population's gates to the plot with
  # matching channels.
  add_pop_gates <- function(p, gates_log, x, y) {
    if (is.null(gates_log)) {
      return(p)
    }
    for (pop in c("prochloro", "picoeuk", "synecho", "croco", "beads")) {
      if (!is.null(gates_log[[pop]])) {
        poly <- gates_log[[pop]]$poly
        if ((x %in% colnames(poly)) && (y %in% colnames(poly))) {
          p <- p + geom_path(data = as_tibble(poly), aes(.data[[x]], .data[[y]]), col = "red3")
        }
      }
    }
    p
  }
  fscchl.g <- plot_cytogram(opp, para.x = "fsc_small", para.y = "chl_small", transform = T, bins = 100, xlim = lim2, ylim = lim2)
  fscchl.g <- add_pop_gates(fscchl.g, gates_log, "fsc_small", "chl_small")
  fscpe.g <- plot_cytogram(opp, para.x = "fsc_small", para.y = "pe", transform = T, bins = 100, xlim = lim2, ylim = lim2)
  fscpe.g <- add_pop_gates(fscpe.g, gates_log, "fsc_small", "pe")
  chlpe.g <- plot_cytogram(opp, para.x = "chl_small", para.y = "pe", transform = T, bins = 100, xlim = lim2, ylim = lim2)
  chlpe.g <- add_pop_gates(chlpe.g, gates_log, "chl_small", "pe")
  # Plot vct
  fsc.v <- plot_histogram(opp, para.x = "fsc_small", xlim = lim2)
  chl.v <- plot_histogram(opp, para.x = "chl_small", xlim = lim2)
  pe.v <- plot_histogram(opp, para.x = "pe", xlim = lim2)
  d1.v <- plot_histogram(opp, para.x = "D1", xlim = lim2)
  fscchl.v <- plot_vct_cytogram(opp, para.x = "fsc_small", para.y = "chl_small", xlim = lim2, ylim = lim2)
  fscpe.v <- plot_vct_cytogram(opp, para.x = "fsc_small", para.y = "pe", xlim = lim2, ylim = lim2)
  chlpe.v <- plot_vct_cytogram(opp, para.x = "chl_small", para.y = "pe", xlim = lim2, ylim = lim2)
  # virtualcore sensitivity
  low <- evt %>% filter(D1 == 0 | D2 == 0) # particles with no D1 or D2 signal
  satur <- evt %>% filter(D1 == max(D1) | D2 == max(D2)) # particles with saturated D1 or D2 signal
  unknown <- opp %>% filter(pop == "unknown")
  core <- tibble(
    nosignal = 100 * nrow(low) / nrow(evt),
    saturated = 100 * nrow(satur) / nrow(evt),
    background = 100 * nrow(unknown) / nrow(opp)
  ) %>%
    tidyr::pivot_longer(everything(), names_to = "sensitivity")
  # Plot vc
  sensi <- core %>% ggplot() +
    geom_col(aes(sensitivity, value), alpha = 0.5, fill = "grey") +
    theme_bw() +
    ylim(0, 100) +
    ylab("Total (%)")

  # Error in beads position
  ref <- ref_filter_params
  vc <- beads %>%
    filter(D1 < ref$beads_D1 + 1.5 * 10^4 & D2 < ref$beads_D2 + 1.5 * 10^4 & pe > 5 * 10^4) %>%
    summarize(
      D1 = 100 * (median(D1) - ref$beads_D1) / ref$beads_D1,
      D2 = 100 * (median(D2) - ref$beads_D2) / ref$beads_D2,
      fsc = 100 * (median(fsc_small) - ref$beads_fsc_small) / ref$beads_fsc_small
    ) %>%
    tidyr::pivot_longer(everything(), names_to = "pmt", values_to = "drift")

  # Plot drift
  drift <- vc %>% ggplot() +
    geom_col(aes(pmt, drift), alpha = 0.5, fill = "red3") +
    geom_hline(yintercept = 0, lty = 2) +
    theme_bw() +
    ylim(-50, 50) +
    ylab("drift (%)")

  p <- ggpubr::ggarrange(chl.v, fscchl.v, fscchl.g, fsc.v, fscpe.v, fscpe.g, pe.v, chlpe.v, chlpe.g, d1.v, sensi, drift, nrow = 4, ncol = 3, common.legend = T)
  title <- paste0(inst, " / ", min(evt$date), " - ", max(evt$date))
  p <- ggpubr::annotate_figure(p, top = ggpubr::text_grob(title, face = "bold", size = 14))
  p
}

parser <- optparse::OptionParser(usage = "usage: subsample-plots.R --repo-db-url URL --subsample DIR --out DIR")

parser <- optparse::add_option(parser, c("--repo-db-url"),
  type = "character", default = "https://github.com/seaflow-uw/realtime-dbs",
  help = "Realtime Popcycle database git repository URL.",
  metavar = "URL"
)
parser <- optparse::add_option(parser, c("--subsample"),
  type = "character", default = "",
  help = "Subsample data directory. Required.",
  metavar = "DIR"
)
parser <- optparse::add_option(parser, c("--out"),
  type = "character", default = "",
  help = "Output directory. Required.",
  metavar = "DIR"
)

parser <- optparse::add_option(parser, "--quantile",
  type = "double", default = 2.5,
  help = "OPP filtering quantile (2.5, 50 or 97.5). Default: %default"
)
p <- optparse::parse_args2(parser)
quantile_ <- p$options$quantile
if (!quantile_ %in% c(2.5, 50, 97.5)) {
  stop("--quantile must be 2.5, 50 or 97.5")
}
if (p$options$subsample == "" || p$options$out == "") {
  message("error: must specify all of --subsample, --out")
  optparse::print_help(parser)
  quit(save = "no", status = 10)
}

subsample_dir <- p$options$subsample
out_dir <- p$options$out
repo_db_url <- p$options$repo_db_url

if (!dir.exists(subsample_dir)) {
  message(paste0(subsample_dir, " does not exist"))
  quit(save = FALSE, status = 11)
}

if (!dir.exists(out_dir)) {
  message(paste0("creating output directory ", out_dir))
  dir.create(out_dir, recursive = TRUE)
}

repo_dir <- file.path(out_dir, "realtime-dbs")

if (!dir.exists(repo_dir)) {
  status <- system2("git", c("clone", repo_db_url, repo_dir))
  if (status == 127) {
    stop("could not clone ", repo_db_url)
  }
}

orig_dir <- getwd()
setwd(repo_dir)
status <- system2("git", c("pull"))
if (status == 127) {
  stop("could not pull latest for ", repo_db_url)
}
setwd(orig_dir)

dbs <- list.files(file.path(repo_dir, "dbs"), pattern = ".*\\.db$", full.names = TRUE)
dated_msg("found ", length(dbs), " db files")
for (db in dbs) {
  dated_msg("looking for subsampled particle data for ", db)
  match <- stringr::str_match(basename(db), pattern = "(.+)_([^_]+)\\.db$")
  if (ncol(match) != 3) {
    dated_msg("could not parse database name ", basename(db))
    next
  }
  cruise <- match[1, 2]
  inst <- match[1, 3]

  data_dir <- file.path(subsample_dir, cruise, inst)
  if (!dir.exists(data_dir)) {
    dated_msg(glue::glue("no subsampled data directory for {cruise}/{inst}"))
    next
  }
  dated_msg("found subsampled particle data folder in ", data_dir)
  cruise_out_dir <- file.path(out_dir, cruise, inst)
  if (!dir.exists(cruise_out_dir)) {
    dir.create(cruise_out_dir, recursive = T)
  }

  # Get reference filter parameters
  reference_filter_params <- tryCatch(
    read.csv(file.path(script_dir, "filter", paste0("reference_filter_params_", inst, ".csv"))),
    error = function(e) {
      message(e)
      message()
      return(NULL)
    }
  )
  if (is.null(reference_filter_params)) {
    dated_msg("could not find reference filter parameters for ", inst)
    next
  }
  reference_filter_params <- reference_filter_params %>% filter(quantile == quantile_)
  dated_msg("using reference filter parameters for instrument ", inst)
  dated_msg(paste(capture.output(reference_filter_params), collapse = "\n"))

  # Get db tables once for all files in this cruise
  filter_plan <- get_filter_plan_table(db)
  filter_table <- get_filter_table(db)
  gating_plan <- get_gating_plan_table(db)
  gating_table <- get_gating_table(db)
  poly_table <- get_poly_table(db)

  for (folder in sort(list.dirs(data_dir, full.names = T, recursive = F))) {
    message("")
    dated_msg("  folder = ", folder)
    date_str <- basename(folder)
    earliest_date <- lubridate::ymd_hms(date_str)

    # Read parquet files
    beads_file <- list.files(folder, pattern = ".*\\.beadSample\\.parquet$", full.names = T)
    if (length(beads_file) != 1) {
      dated_msg("  could not find beads data file")
      next
    }
    dated_msg("  found bead data in ", beads_file[1])

    evt_file <- list.files(folder, pattern = ".*\\.fullSample\\.parquet$", full.names = T)
    if (length(evt_file) != 1) {
      dated_msg("  could not find full EVT data file")
      next
    }
    dated_msg("  found full EVT data in ", evt_file[1])

    opp_file <- list.files(folder, pattern = ".*\\.opp\\.sample\\.parquet$", full.names = T)
    if (length(opp_file) != 1) {
      dated_msg("  could not find OPP data file")
      next
    }
    dated_msg("  found OPP data in ", opp_file[1])

    # Get filter and gating params for this date range
    filter_params_res <- get_filter_params(filter_table, filter_plan, earliest_date)
    filter_params <- filter_params_res$filter_params
    filter_params <- filter_params
    if (is.null(filter_params)) {
      dated_msg("  could not find filter params for timestamp ", date_str)
      next
    }
    dated_msg("found filter params for ", date_str, ", id = ", filter_params_res$id)
    # message(paste(capture.output(filter_params), collapse = "\n"))
    message(paste(capture.output(filter_plan), collapse = "\n"))

    message("---------")

    gating_params_res <- get_gating_params(gating_table, poly_table, gating_plan, earliest_date)
    gates_log <- gating_params_res$gates.log
    if (is.null(gates_log)) {
      dated_msg("  could not find gating params for timestamp ", date_str)
      next
    }
    dated_msg("found gating params for ", date_str, ", id = ", gating_params_res$id)
    message(paste(capture.output(gating_plan), collapse="\n"))

    message("---------")

    beads_filter_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-beads_filter_cytograms.png"))
    evt_filter_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-full_filter_cytograms.png"))
    opp_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-opp_cytograms.png"))
    vct_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-vct_cytograms.png"))

    need_beads_filter <- !file.exists(beads_filter_img_file)
    need_evt_filter <- !file.exists(evt_filter_img_file)
    need_opp_plot <- !file.exists(opp_img_file)
    need_vct_plot <- !file.exists(vct_img_file)

    beads <- NULL
    evt <- NULL
    opp <- NULL

    if (need_beads_filter || need_vct_plot) {
      beads <- read_parquet(beads_file[1])
    }
    if (need_evt_filter || need_vct_plot) {
      evt <- read_parquet(evt_file[1])
    }
    if (need_opp_plot || need_vct_plot) {
      opp <- read_parquet(opp_file[1]) %>% filter(.data[[paste0("q", quantile_)]])
    }

    # Beads filter plots
    dated_msg("  checking ", beads_filter_img_file)
    if (need_beads_filter) {
      dated_msg("  saving ", beads_filter_img_file)
      png(beads_filter_img_file, width = 1200, height = 900, res = 150)
      try(plot_filter_cytogram(beads, filter_params))
      mtext(paste0(inst, "/", date_str), 3, 2, cex = 1)
      dev.off()
    }

    # Full EVT filter plots
    dated_msg("  checking ", evt_filter_img_file)
    if (need_evt_filter) {
      dated_msg("  saving ", evt_filter_img_file)
      png(evt_filter_img_file, width = 1200, height = 900, res = 150)
      try(plot_filter_cytogram(evt, filter_params))
      mtext(paste0(inst, "/", date_str), 3, 2, cex = 1)
      dev.off()
    }

    # OPP plots
    dated_msg("  checking ", opp_img_file)
    if (need_opp_plot) {
      dated_msg("  saving ", opp_img_file)
      png(opp_img_file, width = 1200, height = 400, res = 150)
      try(plot_opp(opp, paste0(inst, "/", date_str)))
      dev.off()
    }

    # Plot gates with OPP
    dated_msg("  checking ", vct_img_file)
    if (need_vct_plot) {
      dated_msg("  saving ", vct_img_file)
      png(vct_img_file, width = 1200, height = 1600, res = 150)
      try(print(plot_vct(evt, beads, opp %>% select(-any_of("file_id")), reference_filter_params, gates_log, inst, quantile_)))
      dev.off()
    }
  }
}
