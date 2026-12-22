# The candidates' tokenizer: the reference

What `WordPieceTokenizerTests` checks Elenath's tokenizer against (docs/ARCHITECTURE.md, "The candidates'
tokenizer").

- `vocab.txt`: BERT's uncased WordPiece vocabulary, 30,522 pieces, one a line, its id its line number from 0.
  SHA-256 `07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3`. It is the same file in all four
  candidate embedding models (bge-small-en-v1.5, snowflake-arctic-embed-s, e5-small-v2, all-MiniLM-L6-v2) and
  comes from Google's BERT (https://github.com/google-research/bert), under the Apache License 2.0
  (`LICENSE-vocab.txt`). It is unchanged.
- `reference.json`: the ids Hugging Face's `tokenizers` 0.23.3 gives for a fixed set of texts, with special
  tokens in the text read as text. `scripts/embedding/tokenizer-reference.py` makes it from any of the four
  candidates' `tokenizer.json` files; they give the same ids.

The tests read these files from the source tree (`#filePath`): the core's tests have no resources.
