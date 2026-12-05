/// NDJSON server for handling tiklighten plugin requests
mod logic;

use std::io::{BufRead, Write};

use serde::Deserialize;

/// Default value for min_count
const DEFAULT_MIN_FREQ: usize = 5;

#[derive(Deserialize)]
struct Request {
    /// Unique id for the request
    // Any arbitrary value that can be deep compared can be used here, strings, integers
    id: serde_json::Value,
    /// Identifiers to color
    identifiers: Vec<logic::Identifier>,
    /// Which BPE to use
    encoding: Option<String>,
    /// Minimum number of occurences of a token needed for the token to be highlighted
    min_count: Option<usize>,
}

fn process(req: &Request) -> Result<logic::Analysis, String> {
    let encoding = req.encoding.as_deref().unwrap_or("cl100k_base");
    let bpe = logic::get_bpe(encoding)?;
    Ok(logic::analyze(
        &req.identifiers,
        &bpe,
        req.min_count.unwrap_or(DEFAULT_MIN_FREQ),
    ))
}

fn send(out: &mut impl Write, obj: &serde_json::Value) {
    // TODO: Handle this failing? No nice way to handle it though
    let _ = writeln!(out, "{obj}");
    let _ = out.flush();
}

fn main() {
    let stdin = std::io::stdin();
    let mut stdout = std::io::stdout();

    for line in stdin.lock().lines() {
        // Just break the loop if stdin is broken
        let line = match line {
            Ok(line) => line,
            Err(_) => break,
        };
        let line = line.trim();
        if line.is_empty() {
            continue;
        }

        let req: Request = match serde_json::from_str(line) {
            Ok(req) => req,
            Err(_) => {
                // TODO: Report back a sanitized version of this error, in debug mode? Probably
                // requires us to take some care with stripping the binary
                send(
                    &mut stdout,
                    &serde_json::json!({"id": null, "error": "invalid json"}),
                );
                continue;
            }
        };

        let result = process(&req);
        let id = req.id;
        let resp = match result {
            Ok(analysis) => serde_json::json!({
                "id": id,
                "tokens": analysis.spans,
                "active": analysis.active,
            }),
            Err(err) => serde_json::json!({"id": id, "error": err}),
        };
        send(&mut stdout, &resp);
    }
}
