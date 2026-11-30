# Agent instructions

## Project overview

TermOne Plus is an Android terminal emulator. The main application is in `term`, terminal rendering and input handling are in `emulatorview`, and native terminal support is in `libtermexec`.

## Working in this repository

- Keep Android application changes in the relevant module, and preserve the existing Java and Android resource conventions.
- The UI, settings, and localized resources are mainly under `term/src/main/`.
- Terminal key behavior belongs in the terminal input path (`EmulatorView` and related key listener classes); avoid sending shell text for keys that should behave as key events or modifiers.
- When changing user-visible strings, update the default English resources and follow the existing localization approach without overwriting unrelated translations.
- Keep changes focused and do not edit generated build output or vendored files unless the task requires it.
- Do not run builds or tests unless the user asks for verification.

## Current requested direction

The planned UI change is to replace reliance on volume buttons for terminal special keys with an on-screen, Termux-style extra-keys row. Preserve ordinary hardware volume behavior and consider keyboard visibility, screen orientation, and terminal input focus when implementing it.
