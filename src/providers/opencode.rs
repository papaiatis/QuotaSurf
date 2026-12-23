use super::{Meter, Provider, Window, remaining};
use crate::cli::{Cli, Result};
use serde_json::Value;

pub const PROVIDER: Provider = Provider {
    id: "OpenCode",
    binary: "opencode",
    fetch,
};

fn fetch(cli: &Cli) -> Result<Vec<Meter>> {
    Ok(parse(&cli.json(&[
        "api",
        "get",
        "/api/experimental/usage/limits",
    ])?))
}

fn parse(v: &Value) -> Vec<Meter> {
    [
        ("rolling", Window::FiveHour),
        ("weekly", Window::Weekly),
        ("monthly", Window::Monthly),
    ]
    .into_iter()
    .map(|(key, window)| {
        let w = &v["data"]["go"][key];
        // OpenCode reports a moving "now + 5h" even before the first request.
        let idle = window == Window::FiveHour && w["percent"].as_f64() == Some(0.);
        Meter {
            group: String::new(),
            window,
            left: remaining(&w["percent"]),
            reset: w["resetsAt"].as_i64().filter(|_| !idle).map(|t| t / 1000),
        }
    })
    .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::providers::tidy;
    use serde_json::json;

    #[test]
    fn opencode_idle_or_missing_windows_have_no_invented_reset() {
        let rows = tidy(parse(
            &json!({"data":{"go":{"rolling":{"percent":0,"resetsAt":1700000000000_i64},"weekly":{"percent":20,"resetsAt":1700000000000_i64}}}}),
        ));
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].reset, None);
        assert_eq!(rows[1].reset, Some(1700000000));
    }
}
