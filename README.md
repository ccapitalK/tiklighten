# Tiktoken

A tiktoken based highlighting plugin for identifiers in source code. Can be easily extended to cover pretty
much every programming language that is supported by tree-sitter.

## AI Disclosure

The initial version of this was rapidly prototyped with an LLM, to find weridness in the API surface area.
I then rewrote it here, auditing the code and rewriting the parts that were janky. Future development will
probably be human centric, but I'm not opposed to using AI for this so that may change, I'm mostly avoiding
it because I hate when my development tooling is janky.
