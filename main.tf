provider "datadog" {
  api_key = var.api_key
  app_key = var.app_key
}

locals {
  service_filter = "service:${var.service},env:${var.env}"
}

# One dashboard per service. Three widgets answer the three questions an
# on-call engineer asks first: how slow, how broken, how saturated.
resource "datadog_dashboard" "service" {
  title       = "[${var.env}] ${var.service} overview"
  description = "Latency, errors, and saturation for ${var.service} in ${var.env}."
  layout_type = "ordered"
  notify_list = []
  template_variable {
    name    = "service"
    prefix  = "service"
    default = var.service
  }

  widget {
    timeseries_definition {
      title = "Latency p50 / p95 / p99"
      request {
        q            = "avg:trace.requests.latency.p50{${local.service_filter}}"
        display_type = "line"
      }
      request {
        q            = "avg:trace.requests.latency.p95{${local.service_filter}}"
        display_type = "line"
      }
      request {
        q            = "avg:trace.requests.latency.p99{${local.service_filter}}"
        display_type = "line"
      }
      yaxis {
        label = "seconds"
      }
    }
  }

  widget {
    timeseries_definition {
      title = "Error rate"
      request {
        q            = "avg:trace.requests.errors{${local.service_filter}}.as_rate()"
        display_type = "line"
      }
      yaxis {
        label = "errors per second"
      }
    }
  }

  widget {
    toplist_definition {
      title = "Saturation: top hosts by CPU"
      request {
        q = "top(avg:system.cpu.user{${local.service_filter}} by {host}, 10, 'mean', 'desc')"
      }
    }
  }
}

# Error rate monitor. Thresholds are deliberately loose: a 5% error rate
# for 5 minutes is a real incident, not a blip.
resource "datadog_monitor" "high_error_rate" {
  name    = "[${var.env}] ${var.service} high error rate"
  type    = "metric alert"
  message = <<-EOT
    Error rate for ${var.service} in ${var.env} is above ${var.error_rate_critical * 100}% for 5 minutes.
    Runbook: ${var.runbook_url}
    Team: ${var.team}
    ${var.notify_channel}
  EOT

  query = "avg(last_5m):(sum:trace.requests.errors{${local.service_filter}}.as_count() / sum:trace.requests.hits{${local.service_filter}}.as_count()) > ${var.error_rate_critical}"

  monitor_thresholds {
    critical = var.error_rate_critical
    warning  = var.error_rate_warning
  }

  notify_no_data    = false
  new_group_delay   = 60
  renotify_interval = 60
  tags              = ["service:${var.service}", "env:${var.env}", "team:${var.team}"]
}

# Latency monitor. p95 above 1 second for 10 minutes means users feel it.
resource "datadog_monitor" "high_latency" {
  name    = "[${var.env}] ${var.service} high latency"
  type    = "metric alert"
  message = <<-EOT
    p95 latency for ${var.service} in ${var.env} is above ${var.latency_p95_critical_seconds}s for 10 minutes.
    Runbook: ${var.runbook_url}
    Team: ${var.team}
    ${var.notify_channel}
  EOT

  query = "avg(last_10m):avg:trace.requests.latency.p95{${local.service_filter}} > ${var.latency_p95_critical_seconds}"

  monitor_thresholds {
    critical = var.latency_p95_critical_seconds
    warning  = var.latency_p95_critical_seconds / 2
  }

  notify_no_data    = false
  new_group_delay   = 60
  renotify_interval = 60
  tags              = ["service:${var.service}", "env:${var.env}", "team:${var.team}"]
}


# Saturation monitor. The dashboard already showed top hosts by CPU, but
# nothing alerted on it, so a host could sit pegged until the latency
# monitor fired and the cause still had to be hunted down. This closes
# that gap: sustained high CPU on any host in the service filter pages
# with the host in the group, so the first check is that host.
resource "datadog_monitor" "high_cpu" {
  name    = "[${var.env}] ${var.service} high host CPU"
  type    = "metric alert"
  message = <<-EOT
    Host CPU for ${var.service} in ${var.env} is above ${var.cpu_critical_percent}% for 15 minutes on {{host.name}}.
    Check the saturation widget on the service dashboard first, then the top processes on that host.
    Runbook: ${var.runbook_url}
    Team: ${var.team}
    ${var.notify_channel}
  EOT

  query = "avg(last_15m):avg:system.cpu.user{${local.service_filter}} by {host} > ${var.cpu_critical_percent}"

  monitor_thresholds {
    critical = var.cpu_critical_percent
    warning  = 75
  }

  notify_no_data    = false
  new_group_delay   = 60
  renotify_interval = 60
  tags              = ["service:${var.service}", "env:${var.env}", "team:${var.team}"]
}

# SLO: 99.9% of requests succeed over a rolling 30 days. The monitor
# alerts on error ratio; the SLO is the contract the error budget tracks.
resource "datadog_service_level_objective" "availability" {
  name        = "${var.service} availability (${var.env})"
  description = "99.9% of requests succeed over 30 days."
  type        = "metric"

  query {
    numerator   = "sum:trace.requests.hits{${local.service_filter}}.as_count() - sum:trace.requests.errors{${local.service_filter}}.as_count()"
    denominator = "sum:trace.requests.hits{${local.service_filter}}.as_count()"
  }

  thresholds {
    timeframe = "30d"
    target    = 99.9
    warning   = 99.95
  }

  tags = ["service:${var.service}", "env:${var.env}", "team:${var.team}"]
}
