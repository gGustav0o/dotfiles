# ASCII Art Assets

This directory contains terminal art assets used by optional dotfiles UI
surfaces.

## Frame Asset Contract

Animated frame files use named frame sections:

```text
[frame idle]
...

[frame success]
...
```

Rules:

- Frame names are stable ids for renderers.
- Frame content is UTF-8 text.
- Do not store trailing spaces.
- Blank lines inside a frame are allowed.
- Renderers pad frame lines at runtime instead of relying on stored whitespace.
- Frames in the same animation may have different source widths or heights; the
  renderer normalizes them to a requested panel size.
- Assets are data files only. They must not contain executable PowerShell.

Recommended semantic frame names:

| Name | Use |
| --- | --- |
| `idle-*` | Resting or neutral state. |
| `loop-*` | Normal checking/installing loop. |
| `exists` | Component already exists. |
| `success` | Component installed successfully. |
| `failed` | Component failed. |

Renderers should fall back to the first available frame when a requested frame
name is missing.
