mod cli;
mod providers;

use cli::{Cli, Result};
use providers::Provider;
use serde_json::{Value, json};
use std::env;

fn collect(id: &str, executable: Option<&str>) -> Result<Value> {
    let provider = Provider::find(id).ok_or("Unknown provider")?;
    let cli = Cli::new(provider.binary, executable)?;
    let rows: Vec<Value> = provider
        .meters(&cli)?
        .into_iter()
        .map(|m| json!({"group":m.group,"window":m.window.label(),"left":m.left,"reset":m.reset}))
        .collect();
    if rows.is_empty() {
        return Err(cli::NO_QUOTA.into());
    }
    Ok(json!({"rows":rows}))
}

fn main() {
    let id = env::args().nth(1).unwrap_or_default();
    let executable = env::args().nth(2);
    let result =
        collect(&id, executable.as_deref()).unwrap_or_else(|e| json!({"error":e.to_string()}));
    println!("{result}");
}
