# Datadog Dashboards as Code

Datadog dashboards, monitors, an SLO, and one alert triage workflow, all managed with the Terraform Datadog provider. The point is that observability config gets the same treatment as app code: reviewed, versioned, and reproducible.

## What it creates

- **One service dashboard:** latency (p50/p95/p99), error rate, saturation (top hosts by CPU). The three signals an on-call engineer checks first.
- **Three monitors:** error rate above 5% for 5 minutes, p95 latency above 1s for 10 minutes, and host CPU above 85% for 15 minutes grouped by host. The CPU monitor was added because the dashboard showed saturation but nothing alerted on it, so a pegged host only surfaced after latency had already suffered. Thresholds are loose on purpose. An alert should mean something.
- **One SLO:** 99.9% of requests succeed over a rolling 30 days. The SLO is the contract; the monitors are the early warning.
- **One workflow:** when the error monitor fires, the workflow emails a triage summary with the monitor link and the runbook. It does not page anyone and does not change anything. Triage stays a human decision.

## Setup

```bash
export TF_VAR_api_key="your-datadog-api-key"
export TF_VAR_app_key="your-datadog-app-key"
terraform init
terraform plan
terraform apply
```

Keys come from environment variables. They are never committed. The workflow resource needs a registered application key; see the provider docs for `app_key_registration`.

## Variables

| Variable | Default | Notes |
| --- | --- | --- |
| `service` | `web` | Service name in tags and queries |
| `env` | `prod` | Environment tag |
| `team` | `platform` | Owning team |
| `runbook_url` | example link | Replace with your real runbook |
| `notify_channel` | `@slack-alerts` | Where monitor notifications go |
| `triage_email` | `oncall@example.com` | Where the workflow sends summaries |
| `error_rate_critical` / `error_rate_warning` | `0.05` / `0.02` | Error rate thresholds, so staging and prod can tune alerts without editing monitor queries |
| `latency_p95_critical_seconds` | `1` | p95 latency threshold in seconds (warning fires at half of it) |
| `cpu_critical_percent` | `85` | Host CPU threshold for the saturation monitor |

## Screenshots

No screenshot is committed yet. After applying, take one from the Datadog dashboard UI and add it here.

## Notes

- The metric names (`trace.requests.latency.p95`, `trace.requests.errors`, `trace.requests.hits`) assume APM traces with those metric names. Adjust the queries to your own metric names if yours differ.
- Keep thresholds in code review. Changing an alert threshold should go through the same review as changing app code, because a noisy monitor gets ignored and a quiet one gets you paged at 3am for nothing.
- For a second service, copy this stack and change `service`. Do not add a second service to the same state file.
