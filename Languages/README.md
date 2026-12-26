# Languages

One folder per language, in Apple's usual format: left the English text from the code, right the translation. `en.lproj` lists every text.

- Fix a translation: change the right side. `` `Esc` `` between backticks is drawn as a key, `**` is bold, `%@` and `%lld` are filled in later. All of them have to stay.
- Names of Apple's own settings are the exact words of macOS in that language.
- After changing a text in the code, run `Languages/check.sh`. It says which texts are missing or no longer used. The tests check that all languages have the same texts and placeholders.
- A text in the code is translated when it's in `Text("…")`, `Button("…")` and so on, in `String(localized: "…")`, or a `LocalizedStringResource`.
