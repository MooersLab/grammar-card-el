# grammar-card

![Version](https://img.shields.io/static/v1?label=grammar-card-el&message=0.5.2&color=brightcolor)
[![CI](https://github.com/MooersLab/grammar-card-el/actions/workflows/test.yml/badge.svg)](https://github.com/MooersLab/grammar-card-el/actions/workflows/test.yml)
[![License: GPL v3+](https://img.shields.io/badge/License-GPL%20v3%2B-blue.svg)](LICENSE)
[![Emacs](https://img.shields.io/badge/Emacs-28.1%2B-7F5AB6.svg?logo=gnuemacs&logoColor=white)](https://www.gnu.org/software/emacs/)
<!-- [![MELPA](https://melpa.org/packages/grammar-card-badge.svg)](https://melpa.org/#/grammar-card) -->

I wish for Grammarly-style suggestion cards for prose in Emacs.
Since 2024, Grammarly has been impossible to legally integrate with Emacs.
LanguageTool is a good substitute.
It is not quite the same experience as with the Grammarly Web Editor, but it comes close.
This package wraps LanguageTool to provide a similar experience in Emacs.

`grammar-card` underlines writing issues in your buffer and opens a small card next to each one, much like the pop-up in the Grammarly web editor.
The card shows a category label such as "Improve wording", the old text struck through in red, the proposed text in blue, any alternatives, and a short explanation.
One key accepts the suggestion and opens the next card, so you can walk through a whole manuscript with `RET`.
You can customize the package to use a different key to accept the suggested change; I prefer to use `TAB`.

The default backend is [LanguageTool](https://languagetool.org).
It works with the free public server, a Premium account, or a private server on your own computer, which you can install with Homebrew.
I have a premium account, and I accept the suggestions 90% of the time.

![A suggestion card in Emacs](assets/images/card-improve-wording.png)

## Screenshots

The screenshots and GIFs were made with a demonstration backend that returns canned LanguageTool-style suggestions, so you can regenerate them without a network connection (see [Regenerating the screenshots](#regenerating-the-screenshots)).

### Underlines

Spelling, grammar, and punctuation issues get a red underline.
Wording and style issues get a blue underline.
Text inside source blocks is not checked, so `teh-variable` in the code block is left alone.

![Red and blue underlines in an Org buffer](assets/images/underlines.png)

### Cards

A card with several alternatives.
Press `1` to `9` to pick one.

![A spelling card with four alternatives](assets/images/card-alternatives.png)

A grammar card.

![A grammar card that proposes an error in place of a error](assets/images/card-grammar.png)

### Accepting with RET alone

If you accept most suggestions as they are, turn on `grammar-card-ret-accepts`.
Then rest the cursor on an underline, wait for the card, and press `RET`.
You do not need to press `C-c g a` first.

```elisp
(setq grammar-card-ret-accepts t)
```

With `use-package`, put it under `:custom`.

```elisp
(use-package grammar-card
  :custom
  (grammar-card-ret-accepts t))
```

`RET` accepts only while a card is showing for the issue under the cursor.
When no card is showing, or the issue has no suggestion, `RET` does its usual job, such as `org-return` or inserting a newline.
The card shows `RET accept` in its bottom line when this option is on.
You can also turn it on or off for the session with `R` in the menu.

### Using TAB or another key

If another package already uses `RET` (some LaTeX setups do), pick a different quick-accept key with `grammar-card-quick-accept-keys`.
It takes a list, so you can keep `RET` and add `TAB`, or use `TAB` alone.

```elisp
(setq grammar-card-ret-accepts t
      grammar-card-quick-accept-keys '("TAB"))
```

Put these lines before `(require 'grammar-card)`, or use `setopt` or `:custom` in `use-package`.
After a plain `setq` in a running Emacs, run `M-x grammar-card-refresh-keys`.
`TAB` accepts the suggestion only while a card is showing for the issue under the cursor, so indentation works everywhere else.

### If RET still inserts a newline

1. Restart Emacs after `straight-pull-package` and `straight-rebuild-package`. A running Emacs keeps the old definitions.
2. Check that the option exists with `M-x describe-variable RET grammar-card-ret-accepts`. If Emacs does not know it, the old version is still loaded.
3. Wait for the card to appear before you press the key. The key accepts only while the card is showing.
4. With the card showing, run `C-h k RET`. The help window names the command that `RET` runs at that spot. If it is not `grammar-card-accept`, another package has a higher-priority binding (for example, Evil or a global override map). Switch to `TAB` as shown above.

![RET accepts the suggestion of the card under the cursor](assets/images/demo-ret-accepts.gif)

## Close, next, and reject from the card

While a card is showing for the issue under the cursor, these keys act on it directly, with no `C-c g a` first.
Their names appear in the bottom line of the card.

| Key | Action |
|:--|:--|
| `ESC` | Close the card. It stays closed until the cursor leaves the issue. |
| `M-n` | Go to the next issue and open its card |
| `M-p` | Go to the previous issue |
| `M-r` | Reject the suggestion (hide this issue for this buffer) |

When no card is showing, these keys keep their usual jobs.
Change them with `grammar-card-card-keys`.

```elisp
(setopt grammar-card-card-keys
        '((close . ("<escape>" "C-g"))
          (next . ("M-n"))
          (previous . ("M-p"))
          (reject . ("M-r"))))
```

`ESC` works as a single key in a graphical Emacs.
In a terminal, Emacs reads `ESC` as the start of a Meta key, so add another close key such as `C-g` there.

![ESC, M-n, and M-r acting on the card](assets/images/demo-card-keys.gif)

## The command menu

`C-c g m` opens a transient menu with every command and the current settings.

![The transient menu](assets/images/transient-menu.png)

### Demonstrations

Walking through a document with `C-c g n` and `RET`.

![Accepting suggestions one after another](assets/images/demo-walk.gif)

Cards follow the cursor.
`d` dismisses an issue and `i` ignores its rule.

![Cards that open when the cursor rests on an underline](assets/images/demo-idle.gif)

The transient menu.

![Opening the menu, toggling picky checking, and jumping to an issue](assets/images/demo-menu.gif)

The plain-text card in a terminal (`emacs -nw`), where `2` picks the second alternative.

![A card drawn below the line in a terminal, with an alternative picked by number](assets/images/demo-terminal.gif)

## Why a new package

Grammarly cannot be connected to Emacs.
Grammarly shut down its Text Editor SDK in January 2024 and offers no public checking API.
The unofficial Emacs clients for Grammarly can no longer log in.
Several Emacs packages use LanguageTool, but none of them draws a card with the old and new text side by side and a one-key accept.
The survey of the alternatives is in [docs/existing-options.org](docs/existing-options.org).

## Features

- Red underlines for correctness and blue underlines for clarity, as in Grammarly.
- A floating card (via [posframe](https://github.com/tumashu/posframe)) with the label, a struck-through diff, alternatives, and the explanation.
- A plain-text card below the line in a terminal or without posframe.
- One-key accept, pick an alternative, next, previous, dismiss, and ignore rule.
- After an accept or a dismiss, the next card opens.
- A transient menu with every command and the current settings.
- Paragraphs are rechecked two seconds after you stop typing in them.
- Code blocks, inline code, math, links, comments, and LaTeX commands are skipped in Org, Markdown, and AUCTeX.
- Free public LanguageTool server, Premium account, or a private local server.
- A pluggable backend, so you can write one that asks a large language model.
- Correct positions after emoji and other characters outside the Basic Multilingual Plane.

## Requirements

- GNU Emacs 28.1 or newer, built with native JSON support (the default).
- [transient](https://github.com/magit/transient) 0.4 or newer (built into Emacs 29 and later).
- Optional, [posframe](https://github.com/tumashu/posframe) for the floating card.
- A LanguageTool server. See [Choosing a LanguageTool server](#choosing-a-languagetool-server).

## Installation

### MELPA

The package is not on MELPA yet.
Once it is accepted, install it with `M-x package-install RET grammar-card RET`.

### Using straight.el

```elisp
(straight-use-package 'posframe)
(straight-use-package
 '(grammar-card :type git :host github :repo "MooersLab/grammar-card-el"))

(add-hook 'org-mode-hook #'grammar-card-mode)
(add-hook 'markdown-mode-hook #'grammar-card-mode)
```

The same setup with `use-package` and straight looks like this.

```elisp
(use-package posframe :straight t)

(use-package grammar-card
  :straight (grammar-card :type git :host github :repo "MooersLab/grammar-card-el")
  :hook ((org-mode markdown-mode LaTeX-mode text-mode) . grammar-card-mode)
  :custom
  (grammar-card-language "en-US"))
```

### Using use-package with :vc (Emacs 30 or newer)

```elisp
(use-package grammar-card
  :vc (:url "https://github.com/MooersLab/grammar-card-el" :rev :newest)
  :hook ((org-mode markdown-mode) . grammar-card-mode))
```

### From a clone

```bash
git clone https://github.com/MooersLab/grammar-card-el.git ~/path/to/grammar-card-el
```

```elisp
(add-to-list 'load-path "~/path/to/grammar-card-el")
(require 'grammar-card)
(add-hook 'org-mode-hook #'grammar-card-mode)
```

## Choosing a LanguageTool server

| Choice | `grammar-card-server-url` | Notes |
|:--|:--|:--|
| Free public server | `https://api.languagetool.org` | No setup. About 20 requests a minute. Your text is sent to LanguageTool. |
| Premium account | `https://api.languagetoolplus.com` | More style rules. Set a username and an API key. |
| Local server | `http://localhost:8081` | Private. Best for unpublished manuscripts and grant applications. |

The public and Premium servers send your text to LanguageTool GmbH.
Use the local server for confidential work.
On a Mac with Homebrew, these two commands install the server and start it at login.

```bash
brew install languagetool
brew services start languagetool
```

Then point grammar-card at it.

```elisp
(setq grammar-card-server-url "http://localhost:8081")
```

For a Premium account, keep the API key out of your init file.
One way is an environment variable.

```elisp
(setq grammar-card-server-url "https://api.languagetoolplus.com"
      grammar-card-username "you@example.edu"
      grammar-card-api-key (getenv "LANGUAGETOOL_API_KEY"))
```

Set `grammar-card-level` to `"picky"` (or press `P` in the menu) for more of the "Improve wording" suggestions that Grammarly shows.

## Quick start

1. Turn on `grammar-card-mode` in an Org, Markdown, LaTeX, or text buffer.
2. Wait a moment for the underlines. The mode line shows the count, as in `GC[5]`.
3. Rest the cursor on an underline. The card appears after half a second.
4. Press `C-c g n` to jump to the next issue and start a card session.
5. Press `RET` to accept, `n` for the next card, `d` to dismiss, or `q` to close.

## Command menu reference

`C-c g m` (or `M-x grammar-card-menu`) opens the transient menu.
The top line shows the server, language, checking level, and the number of open issues.

| Group | Key | Command |
|:--|:--|:--|
| Move | `n` | Next issue |
| Move | `p` | Previous issue |
| Move | `a` | Card at point |
| Act | `RET` | Accept suggestion |
| Act | `d` | Dismiss issue |
| Act | `i` | Ignore rule |
| Check | `c` | Check buffer |
| Check | `r` | Check region |
| Check | `x` | Clear underlines |
| Settings | `l` | Language |
| Settings | `P` | Toggle picky checking |
| Settings | `A` | Toggle checking after edits |
| Settings | `R` | Toggle quick accept |
| Settings | `M` | Turn the mode on or off |

## Command reference

### Prefix keys

All commands sit under the prefix `C-c g`.
Change it with `grammar-card-keymap-prefix` before the package loads, or set that option to nil and bind `grammar-card-command-map` yourself.

| Key | Command | What it does |
|:--|:--|:--|
| `C-c g n` | `grammar-card-next` | Jump to the next issue and open its card |
| `C-c g p` | `grammar-card-previous` | Jump to the previous issue |
| `C-c g a` | `grammar-card-show-at-point` | Open the card for the issue at point |
| `C-c g RET` | `grammar-card-accept` | Accept the first suggestion |
| `C-c g d` | `grammar-card-dismiss` | Hide this issue for this buffer |
| `C-c g i` | `grammar-card-ignore-rule` | Ignore this rule (with `C-u`, save it for good) |
| `C-c g c` | `grammar-card-check-buffer` | Check the buffer again |
| `C-c g r` | `grammar-card-check-region` | Check the region |
| `C-c g x` | `grammar-card-clear` | Remove all underlines |
| `C-c g m` | `grammar-card-menu` | Open the transient menu |

### Single keys inside a card session

After `C-c g n`, `C-c g p`, or `C-c g a` opens a card, these single keys work until you press any other key.

| Key | Action |
|:--|:--|
| `RET` | Accept the first suggestion |
| `1` to `9` | Accept that alternative |
| `n` | Next issue |
| `p` | Previous issue |
| `d` | Dismiss |
| `i` | Ignore the rule |
| `q` | Close the card. It stays closed until the cursor leaves the issue. |

## Configuration

| Option | Default | Meaning |
|:--|:--|:--|
| `grammar-card-server-url` | `"https://api.languagetool.org"` | LanguageTool server |
| `grammar-card-language` | `"en-US"` | Language code, or `"auto"` |
| `grammar-card-level` | `"default"` | `"picky"` adds style rules |
| `grammar-card-disabled-rules` | `("WHITESPACE_RULE")` | Rules never reported |
| `grammar-card-auto-check` | `t` | Recheck edited paragraphs |
| `grammar-card-check-delay` | `2.0` | Idle seconds before a recheck |
| `grammar-card-show-delay` | `0.5` | Idle seconds before a card appears; nil turns this off |
| `grammar-card-ret-accepts` | `nil` | One key accepts the suggestion of the card at point |
| `grammar-card-quick-accept-keys` | `("RET")` | The quick-accept keys, such as `("TAB")` |
| `grammar-card-card-keys` | `ESC`, `M-n`, `M-p`, `M-r` | Keys that close, move, or reject from a showing card |
| `grammar-card-advance-after-accept` | `t` | Open the next card after accept or dismiss |
| `grammar-card-use-posframe` | `t` | Use a floating card when possible |
| `grammar-card-card-width` | `56` | Card width in columns |
| `grammar-card-ignored-faces` | code, math, links, comments | Faces that are never checked |
| `grammar-card-backend` | LanguageTool | Function that finds issues |

Use `M-x customize-group RET grammar-card RET` to change the underline and card faces.

## Writing your own backend

A backend is a function of two arguments, the text and a callback.
It must call the callback once with a list of issues.
This sketch flags every use of "utilize".
An LLM backend (for example, one built on gptel) would build the same list from the model's reply.

```elisp
(defun my-backend (text callback)
  "Flag every use of \"utilize\" in TEXT."
  (let (issues (start 0))
    (while (string-match "\\butilize\\b" text start)
      (push (grammar-card--make-issue
             :beg (match-beginning 0) :end (match-end 0)
             :label "Improve wording" :kind 'clarity
             :message "Use the shorter word."
             :replacements '("use") :rule-id "UTILIZE")
            issues)
      (setq start (match-end 0)))
    (funcall callback (nreverse issues))))

(setq grammar-card-backend #'my-backend)
```

## Development

```bash
make test      # 50 ERT tests, no network needed
make compile   # byte-compile, treating warnings as errors
make checkdoc  # check the documentation strings
make live      # send one real request to your LanguageTool server
```

GitHub Actions runs the byte-compiler, checkdoc, and the tests on Emacs 28.2, 29.4, 30.1, and the development snapshot.

### Regenerating the screenshots

The files in `assets/images/` are made by `assets/demo/make-media.sh`.
It runs Emacs under Xvfb with a canned demonstration backend, replays scripted key presses, and captures each step with ImageMagick.

```bash
bash assets/demo/make-media.sh
```

The terminal GIF, `demo-terminal.gif`, is made by a separate Python script that needs [uv](https://docs.astral.sh/uv/) and no display server.

```bash
uv run assets/demo/make-terminal-gif.py
```

## Related packages

These MooersLab packages also help with writing in Emacs.

- [expand-contractions-el](https://github.com/MooersLab/expand-contractions-el) expands English contractions in Emacs buffers and in files on disk.
- [text-replacements-el](https://github.com/MooersLab/text-replacements-el) replaces text in Emacs buffers and files from a two-column CSV table. It fixes common speech-to-text mistakes.
- [restore-latex-backslashes-el](https://github.com/MooersLab/restore-latex-backslashes-el) puts back the backslashes that other programs strip out of LaTeX source.
- [mac-say-tts-el](https://github.com/MooersLab/mac-say-tts-el) reads text aloud with the macOS `say` command, which helps you catch confusing wording.
- [latex-parser-skill-el](https://github.com/MooersLab/latex-parser-skill-el) uses a Claude skill to divide prose into subsections in LaTeX documents.
- [writing-schedule](https://github.com/MooersLab/writing-schedule) makes weekly calendars for managing parallel writing projects.
- [writing-habit-el](https://github.com/MooersLab/writing-habit-el) compares planned and actual writing effort.
- [whisper-dvr](https://github.com/MooersLab/whisper-dvr) transcribes audio files from digital voice recorders in Emacs with whisper.el.
- [emacs32-minimal-init](https://github.com/MooersLab/emacs32-minimal-init) is an initialization file for Emacs 32 configured for writing research papers.

## Status

Under active development, and not yet on MELPA.
The interfaces may still change.

## License

The source code is licensed under the GNU General Public License, version 3 or any later version (GPL-3.0-or-later), the license used by Emacs itself and the license that MELPA reviewers expect for Emacs Lisp packages.
See [LICENSE](LICENSE).

The screenshots and GIFs in `assets/images/` are licensed under the Creative Commons Attribution 4.0 International License (CC BY 4.0).
See [assets/images/LICENSE](assets/images/LICENSE).

## Update history

| Version | Changes | Date |
|:--|:--|:--|
| Version 0.1.0 | Initial commit. LanguageTool backend, underlines, posframe and terminal cards, card session keys, 19 ERT tests. | 12/05/2026 |
| Version 0.2.0 | Added the transient menu, the GPL-3.0-or-later license for MELPA, README.md with badges, screenshots, GIFs, straight.el instructions, and GitHub Actions. Cards now stay inside the frame and inside the paragraph. | 12/05/2026 |
| Version 0.3.0 | Added `grammar-card-ret-accepts`, so `RET` accepts the suggestion of the card at the point without `C-c g a`. Added `R` to the menu to toggle it. | 12/06/2026 |
| Version 0.4.0 | Added `grammar-card-quick-accept-keys`, so `TAB` or another key can accept instead of `RET`. Added `grammar-card-refresh-keys` and troubleshooting notes. | 12/06/2026 |
| Version 0.5.0 | Added close (`ESC`), next (`M-n`), previous (`M-p`), and reject (`M-r`) keys on the card, listed in its bottom line and set by `grammar-card-card-keys`. A closed card stays closed until the cursor moves. Line breaks inside the old text now show as one space. | 12/17/2026 |
| Version 0.5.1 | Split long functions into small named helpers without changing behavior. Replaced two macros that Emacs 31 marks as obsolete. Added 15 ERT tests (48 in total), a terminal GIF, a CC BY 4.0 license for the images, and more related packages. | 12/20/2026 |
| Version 0.5.2 | Fixed two bugs. The card in a terminal now shows the old and new text in their own colors. A card closed with `q` now stays closed until the cursor leaves the issue. Added 2 ERT tests (50 in total). | 12/20/2026 |

## Sources of funding

- NIH: R01 CA242845
- NIH: R01 AI088011
- NIH: P30 CA225520 (PI: R. Mannel)
- NIH: P20 GM103640 and P30 GM145423 (PI: A. West)

## Author

Blaine Mooers, Department of Biochemistry and Physiology, University of Oklahoma Health Campus, blaine-mooers@ou.edu.
