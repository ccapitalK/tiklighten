/// Tokenization logic. Neovim sends us identifiers, we split with tiktoken
use std::{collections::HashMap, rc::Rc};

use serde::{Deserialize, Serialize};

/// One identifier
#[derive(Clone, Deserialize, Serialize)]
pub struct Identifier {
    pub start: usize,
    pub end: usize,
    pub text: Rc<String>,
}

/// Span type to return to lua. Tuple of (start_byte, end_byte, token_id)
pub type Span = (usize, usize, u32);

/// Result, to send back to lua
pub struct Analysis {
    // TODO: Is this in sorted order? <- In the same order that they appeared in the request?
    // The identifier spans that passed the frequency requirements. In the same order that the spans
    // appear in the request
    pub spans: Vec<Span>,
    // Which identifiers have at least one colored spans. In the same order as from the request
    pub active: Vec<Identifier>,
}

// TODO: Use anyhow
/// Load tiktoken encoding by name
pub fn get_bpe(encoding: &str) -> Result<tiktoken_rs::CoreBPE, String> {
    match encoding {
        "cl100k_base" => tiktoken_rs::cl100k_base().map_err(|e| e.to_string()),
        "o200k_base" => tiktoken_rs::o200k_base().map_err(|e| e.to_string()),
        "p50k_base" => tiktoken_rs::p50k_base().map_err(|e| e.to_string()),
        "r50k_base" => tiktoken_rs::r50k_base().map_err(|e| e.to_string()),
        other => Err(format!("Unknown encoding: {other}")),
    }
}

// Do analysis, return colored spans meeting frequency requirements
pub fn analyze(
    identifiers: &[Identifier],
    bpe: &tiktoken_rs::CoreBPE,
    min_count: usize,
) -> Analysis {
    let mut counts: HashMap<u32, usize> = HashMap::new();
    let mut per_identifer: Vec<(Identifier, Vec<Span>)> = Vec::new();

    // Go through the identifiers, calc frequencies, populate spans for each identifier
    for ident in identifiers {
        let ids = bpe.encode_ordinary(&ident.text);
        let mut offsets = Vec::with_capacity(ids.len());
        let mut pos = 0usize;
        for &token_id in &ids {
            // Note: This sucks, with a lot of small allocations, because the api doesn't give us
            // token -> num bytes directly.
            // Note: unwrap is safe because the ids came from tiktoken, it's just defensively
            // setting to 0
            let len = bpe.decode(&[token_id]).map(|s| s.len()).unwrap_or(0);
            offsets.push((pos, pos + len, token_id));
            *counts.entry(token_id).or_insert(0) += 1;
            pos += len;
        }
        per_identifer.push((ident.clone(), offsets));
    }

    // Go through the identifier spans, drop entries that don't meet the frequency requirement,
    // build analysis
    let mut spans = Vec::new();
    let mut active = Vec::new();
    for (ident, offsets) in per_identifer.into_iter() {
        let base = ident.start;
        let mut has_entry = false;
        for (rel_start, rel_end, token_id) in offsets {
            if counts.get(&token_id).copied().unwrap_or(0) >= min_count {
                spans.push((base + rel_start, base + rel_end, token_id));
                has_entry = true;
            }
        }
        if has_entry {
            active.push(ident);
        }
    }

    Analysis { spans, active }
}

// Convenience function
pub fn identifier_subtokens(
    identifiers: &[Identifier],
    bpe: &tiktoken_rs::CoreBPE,
    min_count: usize,
) -> Vec<Span> {
    analyze(identifiers, bpe, min_count).spans
}

#[cfg(test)]
mod tests {
    use super::*;

    // Helper to create identifiers, spaced 100 apart, for the texts
    fn make_identifiers(texts: &[&str]) -> Vec<Identifier> {
        texts
            .iter()
            .enumerate()
            .map(|(i, text)| Identifier {
                start: 100 * i,
                end: 100 * i + text.len(),
                text: Rc::new(text.to_string()),
            })
            .collect()
    }

    fn common_identifiers() -> Vec<Identifier> {
        make_identifiers(&[
            "request_id",
            "response_id",
            "user_id",
            "order_id",
            "item_id",
        ])
    }

    // Using our boilerplate, to test that path
    fn cl100k() -> tiktoken_rs::CoreBPE {
        get_bpe("cl100k_base").unwrap()
    }

    #[test]
    fn frequency_filter_keeps_only_repeated() {
        let identifiers = common_identifiers();
        let spans = identifier_subtokens(&identifiers, &cl100k(), 5);
        assert_eq!(spans.len(), 5);
        // 851 is token of "_id"
        assert!(spans.iter().all(|t| t.2 == 851));
    }

    #[test]
    fn offsets_are_absolute_and_within_identifier() {
        let identifiers = common_identifiers();
        let mut spans = identifier_subtokens(&identifiers, &cl100k(), 5);
        spans.sort();
        let prefix_lens = [7usize, 8, 4, 5, 4];
        for (i, &(start, end, _)) in spans.iter().enumerate() {
            let base = 100 * i;
            assert_eq!(start, base + prefix_lens[i]);
            assert_eq!(end, start + 3); // "_id" is 3 bytes
        }
    }

    #[test]
    fn below_threshold_returns_nothing() {
        let identifiers = common_identifiers();
        let spans = identifier_subtokens(&identifiers, &cl100k(), 6);
        assert!(spans.is_empty());
    }

    #[test]
    fn repeated_identifier_counts_each_subtoken() {
        let identifiers = make_identifiers(&["user_id"; 5]);
        let spans = identifier_subtokens(&identifiers, &cl100k(), 5);
        assert_eq!(spans.len(), 10);
        let ids: std::collections::HashSet<_> = spans.iter().map(|&(_, _, id)| id).collect();
        // user -> 882, id -> 851
        assert_eq!(ids, std::collections::HashSet::from([882u32, 851]));
    }

    #[test]
    fn active_contains_only_identifiers_with_frequent_subtokens() {
        let identifiers = make_identifiers(&[
            "request_id",
            "response_id",
            "unique_name",
            "user_id",
            "order_id",
        ]);
        let analysis = analyze(&identifiers, &cl100k(), 4);
        let active: Vec<&str> = analysis.active.iter().map(|i| i.text.as_str()).collect();
        assert_eq!(active, vec!["request_id", "response_id", "user_id", "order_id"]);
        assert!(!active.contains(&"unique_name"));
    }
}
