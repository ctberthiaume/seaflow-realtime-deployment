#' Get filter parameters matching date or NULL if no params are found within
#' the date range.
get_filter_params <- function(db, dt) {
  filter_id <- popcycle:::add_filter_ids(tibble::tibble(date = dt), db)
  filter_params <- tryCatch(
    get_filter_params_by_id(db, filter_id$filter_id[1]),
    error = function(e) {
      message(e)
      return(NULL)
    }
  )
  return(list(id=filter_id$filter_id[1], filter_params=filter_params))
}

#' Get gating parameters matching date or NULL if no params are found within
#' the date range.
get_gating_params <- function(db, dt) {
  gating_id <- popcycle:::add_gating_ids(tibble::tibble(date = dt), db)
  gates <- tryCatch(
    get_gating_params_by_id(db, gating_id$gating_id[1]),
    error = function(e) {
      message(e)
      return(NULL)
    }
  )
  if (is.null(gates)) {
    return(NULL)
  }

  return(list(id=gating_id$gating_id[1], gates.log=gates$gates.log))
}

plot_opp <- function(opp, title_text) {
  par(mfrow = c(1, 3))
  plot_cyt(opp, para.x = "fsc_small", para.y = "chl_small")
  plot_cyt(opp, para.x = "fsc_small", para.y = "pe")
  title(title_text)
  plot_cyt(opp, para.x = "chl_small", para.y = "pe")
}

plot_vct <- function(evt, beads, opp, ref_filter_params, gates_log, inst, quantile_ = 50) {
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
    return(p)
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
  unknown <- opp %>% filter(pop == "unknown" & pop != "beads")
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
  return(p)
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
parser <- optparse::add_option(parser, "--renv",
  type = "character", default = "", metavar = "dir",
  help = "Optional renv directory to use. Requires the renv package."
)

p <- optparse::parse_args2(parser)
if (p$options$subsample == "" || p$options$out == "") {
  message("error: must specify all of --subsample, --out")
  optparse::print_help(parser)
  quit(save = "no", status = 10)
}

library(popcycle)
library(tidyverse)
quantile_ <- 50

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
message("found ", length(dbs), " db files")
for (db in dbs) {
  message("looking for subsampled particle data for ", db)
  match <- stringr::str_match(basename(db), pattern = "(.+)_([^_]+)\\.db$")
  if (ncol(match) != 3) {
    message("could not parse database name ", basename(db))
    next
  }
  cruise <- match[1, 2]
  inst <- match[1, 3]

  data_dir <- file.path(subsample_dir, cruise, inst)
  if (!dir.exists(data_dir)) {
    message(glue::glue("no subsampled data directory for {cruise}/{inst}"))
    next
  }
  message("found subsampled particle data folder in ", data_dir)
  cruise_out_dir <- file.path(out_dir, cruise, inst)
  if (!dir.exists(cruise_out_dir)) {
    dir.create(cruise_out_dir, recursive = T)
  }

  # Get reference filter parameters
  reference_filter_params <- tryCatch(
    read_reference_filter_params(inst),
    error = function(e) {
      message(e)
      message()
      return(NULL)
    }
  )
  if (is.null(reference_filter_params)) {
    message("could not find reference filter parameters for ", inst)
    next
  }
  reference_filter_params <- reference_filter_params %>% filter(quantile == quantile_)
  message("using reference filter parameters for instrument ", inst)
  message(paste(capture.output(reference_filter_params), collapse = "\n"))

  for (folder in sort(list.dirs(data_dir, full.names = T, recursive = F))) {
    message("")
    message("  folder = ", folder)
    date_str <- basename(folder)
    earliest_date <- lubridate::ymd_hms(date_str)

    # Read parquet files
    beads_file <- list.files(folder, pattern = ".*\\.beadSample\\.parquet$", full.names = T)
    if (length(beads_file) != 1) {
      message("  could not find beads data file")
      next
    }
    message("  found bead data in ", beads_file[1])

    evt_file <- list.files(folder, pattern = ".*\\.fullSample\\.parquet$", full.names = T)
    if (length(evt_file) != 1) {
      message("  could not find beads data file")
      next
    }
    message("  found full EVT data in ", evt_file[1])

    opp_file <- list.files(folder, pattern = ".*\\.opp\\.sample\\.parquet$", full.names = T)
    if (length(opp_file) != 1) {
      message("  could not find OPP data file")
      next
    }
    message("  found OPP data in ", opp_file[1])

    # Get filter and gating params for this date range
    filter_plan <- get_filter_plan_table(db)
    filter_params_res <- get_filter_params(db, earliest_date)
    filter_params <- filter_params_res$filter_params
    filter_params <- filter_params
    if (is.null(filter_params)) {
      message("  could not find filter params for timestamp ", date_str)
      next
    }
    message("found filter params for ", date_str, ", id = ", filter_params_res$id)
    # message(paste(capture.output(filter_params), collapse = "\n"))
    message(paste(capture.output(filter_plan), collapse = "\n"))

    message("---------")

    gating_plan <- get_gating_plan_table(db)
    gating_params_res <- get_gating_params(db, earliest_date)
    gates_log <- gating_params_res$gates.log
    if (is.null(gates_log)) {
      message("  could not find gating params for timestamp ", date_str)
      next
    }
    message("found gating params for ", date_str, ", id = ", gating_params_res$id)
    message(paste(capture.output(gating_plan), collapse="\n"))

    message("---------")

    # Beads filter plots
    beads_filter_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-beads_filter_cytograms.png"))
    message("  checking ", beads_filter_img_file)
    if (!file.exists(beads_filter_img_file)) {
      message("  saving ", beads_filter_img_file)
      png(beads_filter_img_file, width = 1200, height = 900, res = 150)
      beads <- arrow::read_parquet(beads_file[1])
      try(plot_filter_cytogram(beads, filter_params))
      mtext(paste0(inst, "/", date_str), 3, 2, cex = 1)
      dev.off()
    }

    # Full EVT filter plots
    evt_filter_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-full_filter_cytograms.png"))
    message("  checking ", evt_filter_img_file)
    if (!file.exists(evt_filter_img_file)) {
      message("  saving ", evt_filter_img_file)
      png(evt_filter_img_file, width = 1200, height = 900, res = 150)
      evt <- arrow::read_parquet(evt_file[1])
      try(plot_filter_cytogram(evt, filter_params))
      mtext(paste0(inst, "/", date_str), 3, 2, cex = 1)
      dev.off()
    }

    # Read OPP for OPP and VCT plots
    opp <- arrow::read_parquet(opp_file[1])
    opp <- opp %>% filter(.data[[paste0("q", quantile_)]])

    # OPP plots
    opp_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-opp_cytograms.png"))
    message("  checking ", opp_img_file)
    if (!file.exists(opp_img_file)) {
      message("  saving ", opp_img_file)
      png(opp_img_file, width = 1200, height = 400, res = 150)
      try(plot_opp(opp, paste0(inst, "/", date_str)))
      dev.off()
    }

    # Plot gates with OPP
    vct_img_file <- file.path(cruise_out_dir, glue::glue("{date_str}-vct_cytograms.png"))
    message("  checking ", vct_img_file)
    if (!file.exists(vct_img_file)) {
      message("  saving ", vct_img_file)
      png(vct_img_file, width = 1200, height = 1600, res = 150)
      opp <- arrow::read_parquet(opp_file[1]) %>% select(-c(file_id))
      try(print(plot_vct(evt, beads, opp, reference_filter_params, gates_log, inst)))
      dev.off()
    }
  }
}
