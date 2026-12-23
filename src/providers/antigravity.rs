use super::{Meter, Provider, Window, iso, items};
use crate::cli::{Cli, Result};
use serde_json::Value;

pub const PROVIDER: Provider = Provider {
    id: "Antigravity",
    binary: "agy",
    fetch,
};

fn fetch(cli: &Cli) -> Result<Vec<Meter>> {
    Ok(parse(&cli.json(&["usage", "--json"])?))
}

fn parse(v: &Value) -> Vec<Meter> {
    items(&v["command"]["data"]["groups"])
        .flat_map(|group| {
            items(&group["buckets"]).filter_map(|w| {
                Some(Meter {
                    group: group["name"].as_str().unwrap_or("Models").into(),
                    window: match w["window"].as_str()? {
                        "5h" => Window::FiveHour,
                        "weekly" => Window::Weekly,
                        _ => return None,
                    },
                    left: w["remaining_fraction"].as_f64().map(|p| 100. * p),
                    reset: iso(&w["reset_time"]),
                })
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::providers::tidy;
    use serde_json::json;

    #[test]
    fn antigravity_keeps_groups_and_drops_invalid_values() {
        let rows = tidy(parse(
            &json!({"command":{"data":{"groups":[{"name":"Gemini","buckets":[{"window":"weekly","remaining_fraction":2},{"window":"5h","remaining_fraction":0.32}]},{"buckets":[{"window":"daily","remaining_fraction":1},{"window":"weekly","remaining_fraction":0.5}]}]}}}),
        ));
        assert_eq!(rows.len(), 2);
        assert_eq!(
            (rows[0].group.as_str(), rows[0].left),
            ("Gemini", Some(32.))
        );
        assert_eq!(
            (rows[1].group.as_str(), rows[1].left),
            ("Models", Some(50.))
        );
    }
}
