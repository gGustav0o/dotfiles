# Scripts

Эта директория содержит операционные скрипты для установки и обслуживания terminal dotfiles из репозитория.

Сейчас есть несколько скриптовых артефактов:

- `setup.ps1` - high-level точка входа для чистой машины: bootstrap зависимостей, установка dotfiles, проверка.
- `bootstrap.ps1` - установка внешних программ и PowerShell-модулей из manifest-а.
- `preview-tui.ps1` - безопасный fake preview TUI renderer-а без установки внешних программ.
- `inventory.ps1` - read-only инвентаризация известных расширений и зависимостей.
- `install.ps1` - публичная точка входа установщика.
- `uninstall.ps1` - proof-based удаление только тех install artifacts, которые управляются этим репозиторием.
- `check.ps1` - read-only проверка репозитория, конфигов и install-state.
- `lib/links.ps1` - внутренняя библиотека для безопасной работы со ссылками, директориями и backup-файлами.
- `lib/extensions.ps1` - внутренняя библиотека для чтения manifest-а расширений, выбора профиля, detection и bootstrap-install.
- `runtime/get-cpu-temperature.ps1` - read-only probe температуры CPU для `check.ps1` и PowerShell publisher-а, который передает sample в WezTerm statusline через user var.

Список внешних компонентов находится в корневом `dotfiles.extensions.json`.

Разделение обязанностей:

- `setup.ps1` оркестрирует полный сценарий новой машины.
- `bootstrap.ps1` устанавливает внешние программы и модули.
- `install.ps1` не ставит внешние программы; он проверяет наличие выбранных зависимостей, создает live-ссылки на репозиторий и добавляет managed loader в текущий PowerShell profile.
- `uninstall.ps1` удаляет только доказуемо управляемые live-ссылки и loader blocks; внешние программы, PowerShell-модули и backup-файлы он не трогает.
- `check.ps1` ничего не меняет и валидирует текущее состояние.

## Быстрый Старт

Сначала всегда посмотри план установки:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf
```

На чистой машине, где уже есть `git` и `winget`, используй общий setup:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
```

Посмотреть известные расширения и текущее состояние:

```powershell
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1
```

Поставить только внешние зависимости без линковки dotfiles:

```powershell
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -WhatIf
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1
```

Проверить репозиторий и конфиги:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1
```

Установить все управляемые конфиги, заменив конфликтующие цели после backup:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force
```

Установить только linked-директории WezTerm и Oh My Posh, не трогая PowerShell profile:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force -SkipPowerShellProfile
```

Использовать минимальный профиль расширений:

```powershell
pwsh -NoLogo -NoProfile -File scripts\setup.ps1 -Profile Minimal
```

Отключить конкретный внешний компонент для запуска:

```powershell
pwsh -NoLogo -NoProfile -File scripts\setup.ps1 -ExcludeExtension eza,temperature-monitor
```

Заменить текущий PowerShell profile на минимальный managed loader, сохранив старый профиль в backup:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -ReplacePowerShellProfile
```

`-NoProfile` важен: так текущий пользовательский профиль не влияет на поведение установщика.

## Path Contract

Проект использует два уровня путей.

Source paths - пути внутри репозитория. Они вычисляются от repository root и не зависят от того, где расположен проект на конкретной машине.

Install targets - пользовательские пути конкретной машины, куда ставятся live-ссылки:

| Назначение | Target |
| --- | --- |
| WezTerm config directory | `$HOME\.config\wezterm` |
| WezTerm active entrypoint | `$env:WEZTERM_CONFIG_FILE`, если задан; иначе `$HOME\.wezterm.lua` |
| Oh My Posh config directory | `$HOME\.config\oh-my-posh` |
| PowerShell profile loader | `$PROFILE.CurrentUserCurrentHost` |

Правила:

- `dotfiles.paths` является source of truth для source paths внутри репозитория.
- `scripts/lib/paths.ps1` является adapter-ом для install/check scripts и дополнительно вычисляет install targets.
- `powershell/modules/paths.ps1` является runtime PowerShell adapter-ом поверх `dotfiles.paths`.
- `wezterm/modules/paths.lua` является runtime WezTerm adapter-ом поверх generated Lua data из `wezterm/modules/generated/source_paths.lua`.
- `dotfiles.extensions.json` является source of truth для внешних программ, PowerShell-модулей и capability-компонентов.
- Обычные profile helpers не должны собирать пути к файлам репозитория вручную.
- WezTerm modules не должны хранить machine-local absolute paths; media/config paths берутся из `modules.paths`.
- Machine-local absolute paths не должны появляться в profile/scripts logic, кроме вычисленных install targets.

Runtime PowerShell paths доступны через `$global:DotfilesPaths`:

```powershell
$global:DotfilesPaths.Root
$global:DotfilesPaths.WezTermConfig
$global:DotfilesPaths.OhMyPoshConfig
$global:DotfilesPaths.TerminalTheme
```

Например, `edit-wezterm` открывает `$global:DotfilesPaths.WezTermConfig`, а Oh My Posh module использует `$global:DotfilesPaths.OhMyPoshConfig`.

Runtime WezTerm paths доступны через `wezterm/modules/paths.lua`:

```lua
local paths = require 'modules.paths'
paths.root
paths.wezterm
paths.media
paths.terminal_theme
```

Например, `background.lua` использует `paths.terminal_theme`, а не absolute path вроде `D:/Media/...`.
## install.ps1

`install.ps1` устанавливает репозиторий как live dotfiles. Вместо копирования конфигов он связывает стандартные пользовательские пути с директориями репозитория. После этого изменения в репозитории можно проверять сразу, без повторной установки.

`install.ps1` не устанавливает внешние программы. Он только показывает `Dependency check` для выбранного extension profile. Для установки внешних компонентов используй `bootstrap.ps1` или общий `setup.ps1`.

### Что Устанавливается

| Компонент | Источник в репозитории | Цель на машине |
| --- | --- | --- |
| WezTerm config directory | `wezterm` | `$HOME\.config\wezterm` |
| WezTerm active entrypoint | `wezterm\wezterm.lua` через managed Lua loader | `$env:WEZTERM_CONFIG_FILE`, если задан; иначе `$HOME\.wezterm.lua` |
| Oh My Posh | `oh-my-posh` | `$HOME\.config\oh-my-posh` |
| PowerShell profile loader | `powershell\Microsoft.PowerShell_profile.ps1` | `$PROFILE.CurrentUserCurrentHost` |

WezTerm линкуется всей директорией. Это принципиально: `wezterm\wezterm.lua` загружает Lua-модули из `wezterm\modules` через runtime config directory.

Отдельно установщик управляет active entrypoint-файлом WezTerm. Если задан `$env:WEZTERM_CONFIG_FILE`, loader ставится именно туда. Если переменная не задана, loader ставится в `$HOME\.wezterm.lua`. Это важно, потому что такой entrypoint имеет приоритет над `$HOME\.config\wezterm\wezterm.lua` и иначе может скрыть изменения из репозитория.

Oh My Posh тоже линкуется всей директорией. PowerShell profile ожидает тему по пути `$HOME\.config\oh-my-posh\obsidian-violet-compact.omp.json`.

PowerShell profile не заменяется symlink-ом. Установщик добавляет в существующий профиль managed loader block:

```powershell
# >>> dotfiles managed profile loader >>>
# This block is managed by dotfiles/scripts/install.ps1.
. 'D:\Development\projects\dotfiles\powershell\Microsoft.PowerShell_profile.ps1'
# <<< dotfiles managed profile loader <<<
```

Это оставляет возможность хранить локальные настройки в пользовательском профиле и одновременно грузить профиль из репозитория.

Если текущий profile уже содержит устаревшую полную копию этих dotfiles, используй `-ReplacePowerShellProfile`. В этом режиме установщик копирует старый profile в timestamped backup и оставляет в активном profile только managed loader block. Это убирает дублирование и предотвращает ошибки от старых локальных блоков, например раннего `Set-PSReadLineOption` без interactive guard.

### Runtime PowerShell Profile

`powershell\Microsoft.PowerShell_profile.ps1` является тонким entrypoint-ом. Он dot-source'ит `powershell\modules\profile-loader.ps1`, а loader строит декларативный список profile modules и загружает их с явной политикой ошибок.

Required modules:

- `session.ps1` - session guards, debug output и общие helpers.
- `paths.ps1` - runtime source path contract.

Остальные modules считаются optional: ошибка их загрузки не должна ломать shell. Результаты последней загрузки доступны в `$global:DotfilesProfileLoadResults` со статусами `loaded`, `missing`, `failed` или `skipped`.

Startup splash находится в `powershell\modules\splash.ps1`. Он показывает трехсекундную интерактивную fullscreen-заставку `至尊 / G U S T A V O` с геральдическими драконьими печатями, спокойными регалиями и горизонтальными акцентами вокруг титула. Кадры центрируются по текущему размеру окна терминала, после анимации курсор возвращается на нижнюю строку для prompt.

Splash защищен от неинтерактивного шума:

- запускается только в интерактивной сессии;
- не запускается при redirected input/output;
- не запускается в CI;
- не повторяется в рамках одного PowerShell process;
- пропускается в узком или слишком низком терминале;
- отключается через `DOTFILES_NO_SPLASH=1`.

Отключить для текущей сессии:

```powershell
$env:DOTFILES_NO_SPLASH = '1'
```

Отключить для одного запуска:

```powershell
pwsh -NoLogo -NoProfile -Command '$env:DOTFILES_NO_SPLASH = "1"; . $PROFILE'
```

Runtime profile остается тихим по умолчанию: optional modules вроде PSReadLine, Terminal-Icons, Oh My Posh, splash и WezTerm shell events не должны ломать запуск shell. Для диагностики suppressed startup errors включи debug mode:

```powershell
$env:DOTFILES_DEBUG = '1'
. $PROFILE
```

Debug output пишется через warning stream в формате `dotfiles[component]: message`. Отключить режим:

```powershell
Remove-Item Env:DOTFILES_DEBUG
```

### Параметры

#### `-WhatIf`

Показывает файловые операции, которые были бы выполнены, но ничего не меняет.

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf
```

Для PowerShell profile существующий файл не переносится, а копируется в backup перед добавлением loader-блока:

```text
C:\Users\<User>\Documents\PowerShell\Microsoft.PowerShell_profile.ps1.backup-YYYYMMDD-HHMMSS
```

Запуск:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force
```

#### `-SkipPowerShellProfile`

Пропускает создание или обновление PowerShell profile loader.

Это полезно, если нужно проверить только WezTerm/Oh My Posh или если профиль PowerShell управляется вручную:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force -SkipPowerShellProfile
```

#### `-ReplacePowerShellProfile`

Заменяет текущий PowerShell profile минимальным managed loader-файлом после backup существующего profile.

Это явный opt-in режим для случая, когда `$PROFILE.CurrentUserCurrentHost` содержит старую скопированную версию dotfiles и loader block в конце. Без этого PowerShell сначала выполнит старый локальный код, а только потом загрузит актуальный профиль из репозитория.

`-ReplacePowerShellProfile` нельзя использовать вместе с `-SkipPowerShellProfile`.

Проверить план:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -ReplacePowerShellProfile -WhatIf
```

Применить:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -ReplacePowerShellProfile
```

### Проверка Зависимостей

Перед результатами установки скрипт выводит таблицу `Dependency check`.

Состав таблицы берется из `dotfiles.extensions.json` и выбранного profile:

| Profile | Назначение |
| --- | --- |
| `Minimal` | Только базовый терминал: `pwsh`, `wezterm`, `oh-my-posh`. |
| `Default` | Базовый терминал плюс ежедневные удобства: `rg`, `eza`, `nano`, `PSReadLine`, `Terminal-Icons`. |
| `Full` | Default плюс дополнительные CLI для архивов, preview/fuzzy workflows, smart cd и temperature provider. |

Параметры выбора:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Profile Minimal
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Profile Full -ExcludeExtension temperature-monitor
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -IncludeExtension bat,zoxide
```

Если обязательная зависимость отсутствует, установщик завершится с кодом `1`.

Если отсутствует опциональная зависимость, она будет показана как `optional-missing`, но установка не блокируется.

Если компонент выключен через `-ExcludeExtension`, он будет показан как `disabled` и не будет блокировать установку.

### Статусы Установки

Таблица `Install results` показывает одну строку на управляемый компонент.

| Статус | Значение |
| --- | --- |
| `linked` | Ссылка создана. |
| `would-link` | Ссылка была бы создана в режиме `-WhatIf`. |
| `exists` | Цель уже находится в нужном состоянии. |
| `would-create` | Директория была бы создана в режиме `-WhatIf`. |
| `created` | Создана директория, ссылка или loader file. |
| `updated` | Loader block добавлен или обновлен. |
| `skipped` | Операция пропущена явно, например через `-SkipPowerShellProfile`, или отменена через `ShouldProcess`. |
| `conflict` | Цель существует и не указывает на этот репозиторий. |
| `error` | Source, target, parent directory или backup path не удалось проверить или изменить. Подробность находится в `Detail`. |
| `missing-source` | Ожидаемый source path в репозитории отсутствует. |
| `invalid-source` | Source существует, но имеет неправильный тип: файл вместо директории или наоборот. |

`conflict` - это защитное поведение. Перед `-Force` нужно проверить target path и убедиться, что backup-and-replace ожидаем.

`error` используется для недоступных путей, ошибок чтения, ошибок создания директорий, backup/link/write failures и других случаев, где продолжать небезопасно. Такие ошибки возвращаются как structured result вместо non-terminating PowerShell errors из `Test-Path`/`Get-Item`.

### Exit Codes

| Код | Значение |
| --- | --- |
| `0` | Блокирующих проблем нет. |
| `1` | Отсутствует обязательная зависимость, обнаружен конфликт установки или install operation вернула `error`. |

Parser/runtime errors PowerShell могут дать другие non-zero exit codes.

### Идемпотентность

Установщик рассчитан на повторный запуск.

Если target уже является ссылкой на ожидаемый source path, будет статус `exists`.

Если managed PowerShell loader block уже есть и указывает на текущий репозиторий, будет статус `exists`.

Если managed loader block есть, но указывает на другой путь, блок будет обновлен in-place.

## uninstall.ps1

`uninstall.ps1` удаляет install artifacts, если их ownership можно доказать по текущему repository root.

План без изменений:

```powershell
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1 -WhatIf
```

Удалить все управляемые install artifacts:

```powershell
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1
```

Удалить только выбранные компоненты:

```powershell
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1 -Component WezTerm
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1 -Component WezTermEntrypoint,PowerShellProfile
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1 -Component WezTermConfig
```

Компоненты:

| Component | Что удаляется |
| --- | --- |
| `All` | Все доказуемо управляемые install artifacts. |
| `WezTerm` | Группа: `WezTermEntrypoint` и `WezTermConfig`. |
| `WezTermConfig` | `$HOME\.config\wezterm`, только если это link/junction на `wezterm` текущего репозитория. |
| `WezTermEntrypoint` | Managed block/file активного WezTerm entrypoint, только если он указывает на `wezterm\wezterm.lua` текущего репозитория. |
| `OhMyPosh` | `$HOME\.config\oh-my-posh`, только если это link/junction на `oh-my-posh` текущего репозитория. |
| `PowerShellProfile` | Managed loader block/file в `$PROFILE.CurrentUserCurrentHost`, только если он указывает на профиль текущего репозитория. |

Ownership rules намеренно строгие. Если target существует, но не является ссылкой на этот репозиторий, или managed marker указывает на другой repo path, результат будет `foreign`, и файл не будет изменен.

`uninstall.ps1` не удаляет внешние программы из `dotfiles.extensions.json`, PowerShell-модули, generated repo artifacts и `.backup-YYYYMMDD-HHMMSS` файлы. Backup-файлы создаются как пользовательская точка восстановления, поэтому их восстановление или удаление должно быть явным ручным действием.

### Статусы Удаления

| Статус | Значение |
| --- | --- |
| `removed` | Управляемая ссылка или managed loader file удалены. |
| `updated` | Из файла удален только managed loader block, пользовательский контент сохранен. |
| `would-remove` | Файл или ссылка были бы удалены в режиме `-WhatIf`. |
| `would-update` | Managed block был бы удален из файла в режиме `-WhatIf`. |
| `absent` | Управляемого artifact-а уже нет. |
| `foreign` | Target существует, но ownership этим репозиторием не доказан; изменений нет. |
| `error` | Target не удалось проверить или изменить. |

### Проверка После Установки

Проверить загрузку WezTerm-конфига:

```powershell
wezterm --config-file "$HOME\.config\wezterm\wezterm.lua" show-keys --lua
```

Проверить Oh My Posh config:

```powershell
oh-my-posh config export --config "$HOME\.config\oh-my-posh\obsidian-violet-compact.omp.json" --format json
```

Перезагрузить текущий PowerShell profile:

```powershell
. $PROFILE
```

Если WezTerm уже запущен, перезагрузи конфигурацию из WezTerm или перезапусти терминал.

## check.ps1

`check.ps1` выполняет read-only smoke-check текущего репозитория и установленного состояния. Он ничего не создает, не переносит, не удаляет и не изменяет.

Обычный запуск:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1
```

Строгая проверка установленного состояния:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1 -StrictInstallState
```

### Что Проверяется

| Проверка | Что валидируется |
| --- | --- |
| `PowerShell blocked files` | У `.ps1` файлов нет `Zone.Identifier`, из-за которого `RemoteSigned` требует подпись. |
| `PowerShell syntax` | Все `powershell/**/*.ps1` и `scripts/**/*.ps1` парсятся PowerShell parser-ом. |
| `PowerShell profile modules` | Все module references из `powershell\Microsoft.PowerShell_profile.ps1` существуют. |
| `Active PowerShell profile` | Активный `$PROFILE.CurrentUserCurrentHost` содержит managed loader на профиль из репозитория и предупреждает о старом unmanaged `Set-PSReadLineOption` вне loader block. |
| `WezTerm config` | `wezterm --config-file wezterm\wezterm.lua show-keys --lua` завершается успешно. |
| `CPU temperature sensor` | Для statusline доступен CPU temperature provider через общий probe `scripts\runtime\get-cpu-temperature.ps1`. WezTerm не запускает probe из render-path: PowerShell profile публикует sample в `dotfiles_cpu_temperature`, а WezTerm рендерит последний cached value. На Windows проверяются LibreHardwareMonitor/OpenHardwareMonitor WMI, LibreHardwareMonitor Remote Web Server на `127.0.0.1:8085`, и `MSAcpi_ThermalZoneTemperature`. На Linux проверяются CPU thermal zones из `/sys/class/thermal`. |
| `Oh My Posh JSON` | Theme JSON читается через `ConvertFrom-Json`. |
| `Oh My Posh config` | `oh-my-posh config export` принимает theme config. |
| `Repository media asset` | Ожидаемый asset `media\terminal-themes\nagatoro_dark.png` существует. |
| `Installed WezTerm link` | `$HOME\.config\wezterm` указывает на `wezterm` в репозитории. |
| `Active WezTerm entrypoint` | Активный config entrypoint WezTerm загружает `wezterm\wezterm.lua` из репозитория. |
| `Installed Oh My Posh link` | `$HOME\.config\oh-my-posh` указывает на `oh-my-posh` в репозитории. |

### Статусы Проверки

| Статус | Значение |
| --- | --- |
| `pass` | Проверка прошла. |
| `warn` | Есть несоответствие, но оно не блокирует обычную проверку. |
| `fail` | Обнаружена ошибка, скрипт завершится с кодом `1`. |

Если `PowerShell blocked files` падает после скачивания или распаковки репозитория, сними Windows internet-zone mark: `Get-ChildItem -Path powershell,scripts -Filter *.ps1 -File -Recurse | Unblock-File`.

Install target checks по умолчанию дают warn, если ссылки еще не установлены или target занят другим путем. Это позволяет проверять репозиторий до установки.

С `-StrictInstallState` такие install-state предупреждения становятся `fail`. Используй этот режим после установки или в локальной автоматической проверке, где live-ссылки должны быть настроены.

### Exit Codes

| Код | Значение |
| --- | --- |
| `0` | Нет проверок со статусом `fail`. Возможны `warn`. |
| `1` | Есть хотя бы одна проверка со статусом `fail`. |

### Когда Запускать

Перед содержательными изменениями:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1
```

После изменения PowerShell, WezTerm, Oh My Posh или installer-логики:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force -WhatIf
```

После реальной установки:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1 -StrictInstallState
```

## dotfiles.extensions.json

`dotfiles.extensions.json` описывает внешние компоненты терминального окружения. Это единый manifest для `inventory.ps1`, `bootstrap.ps1`, `setup.ps1` и dependency check в `install.ps1`.

Типы компонентов:

| Kind | Назначение |
| --- | --- |
| `cli` | Внешняя команда в `PATH`, например `rg`, `eza`, `wezterm`. |
| `powershell-module` | PowerShell module, например `Terminal-Icons`. |
| `capability` | Возможность окружения, которая может требовать отдельного приложения или ручного включения, например CPU temperature provider. |

Поля компонента:

| Поле | Назначение |
| --- | --- |
| `id` | Стабильный machine-readable id для `-IncludeExtension` и `-ExcludeExtension`. |
| `name` | Человекочитаемое имя для таблиц. |
| `kind` | Тип detection/install logic. |
| `role` | `required` блокирует выбранный install profile при отсутствии; `optional` не блокирует. |
| `usedBy` | Где компонент используется. |
| `detect` | Правило проверки: command, module или probe. Для CLI можно явно добавить `wingetPackage: true`, если winget-пакет считается валидной установкой даже без команды в `PATH`. |
| `install` | Правило установки через `winget` или `Install-Module`. |
| `postInstall` | Ручные действия после установки, если они нужны. |

Правила расширения manifest-а:

- Добавляй новый компонент в `extensions`.
- Добавляй его id в один или несколько profiles: `Minimal`, `Default`, `Full`.
- Runtime profile должен иметь fallback, если optional-компонента нет.
- Если компонент требует ручного включения, отражай это в `postInstall`, а не прячь в bootstrap logic.
- Используй `detect.wingetPackage: true` только точечно, для пакетов вроде 7-Zip, где установщик winget ожидаемо не публикует команду в `PATH`.
- Не добавляй machine-local absolute paths в manifest.

## inventory.ps1

`inventory.ps1` ничего не меняет. Он показывает, какие компоненты выбраны профилем и что сейчас найдено на машине.

```powershell
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1 -Profile Full
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1 -Profile Full -ExcludeExtension eza,temperature-monitor
```

Статусы:

| Статус | Значение |
| --- | --- |
| `found` | Компонент найден. |
| `missing` | Выбранный required-компонент не найден. |
| `optional-missing` | Выбранный optional-компонент не найден. |
| `disabled` | Компонент явно выключен через `-ExcludeExtension`. |

## bootstrap.ps1

`bootstrap.ps1` устанавливает выбранные внешние компоненты. Он отделен от `install.ps1`, чтобы dotfiles linking оставался безопасным и предсказуемым.

План без изменений:

```powershell
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -WhatIf
```

Установка default profile:

```powershell
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1
```

Минимальная установка:

```powershell
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Minimal
```

Полная установка без CPU temperature provider:

```powershell
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Full -ExcludeExtension temperature-monitor
```

Bootstrap поддерживает `-WhatIf`. Все install operations идут через manifest и возвращают structured results.

Внешние команды в bootstrap/check/setup слое должны запускаться через `Invoke-DotfilesExternalCommand` из `scripts/lib/extensions.ps1`, а не прямым вызовом `& command` или зависимостью от `$LASTEXITCODE`. Это общий effect boundary для процессов: он задает deadline, убивает зависший процесс, возвращает `ExitCode`, `TimedOut`, `DurationMs` и tails stdout/stderr для диагностики.

Timeout policy:

| Сценарий | Timeout |
| --- | --- |
| Короткие detection/config checks | `15-30s` |
| Обычная внешняя команда без явной политики | `120s` |
| Долгие package-manager install операции | `900s` |

Во время выполнения bootstrap печатает понятный plain progress:

```text
Bootstrap profile: Default
Selected: 14; disabled: 0; WhatIf: False
[1/14] pwsh - checking (PowerShell 7)
[1/14] pwsh - exists - C:\Program Files\PowerShell\7\pwsh.exe
...
Bootstrap summary
exists: 8, installed: 6
```

Этот вывод намеренно отделен от install logic. Форматирование находится в `scripts/lib/progress.ps1`, а detection/install logic остается в `scripts/lib/extensions.ps1`.

Bootstrap также имеет параметр `-OutputMode`:

| Режим | Значение |
| --- | --- |
| `Auto` | Режим по умолчанию. В подходящем интерактивном терминале выбирает `Tui`, иначе откатывается в `Plain`. |
| `Plain` | Стабильный line-oriented вывод для обычной консоли, логов и CI. |
| `Tui` | Экспериментальный split-screen renderer. Если терминал не интерактивный или меньше compact-порога `64x20`, откатывается в `Plain`. |

```powershell
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -OutputMode Plain
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -OutputMode Tui -WhatIf
```

TUI renderer находится отдельно в `scripts/lib/tui.ps1`. Он читает frame assets из `ascii-arts`, рендерит split-screen состояние и не содержит logic установки. `scripts/lib/extensions.ps1` не зависит от TUI и остается install/detection engine.

Layout выбирается автоматически: `Full` используется в больших окнах примерно от `100x28`, а `Compact` сохраняет ту же анимацию с более узкой левой областью и сокращенной правой панелью примерно от `64x20`.

Для визуальной проверки TUI без установки есть fake preview:

```powershell
pwsh -NoLogo -NoProfile -File scripts\preview-tui.ps1
pwsh -NoLogo -NoProfile -File scripts\preview-tui.ps1 -DelayMs 120
```

`preview-tui.ps1` проигрывает deterministic fake-события через тот же renderer, который использует bootstrap. Он не читает manifest, не запускает `winget` и не изменяет систему. Если терминал не подходит для TUI, он печатает plain fallback с теми же fake-событиями.

Для ручного ambient-режима есть ritual renderer:

```powershell
ritual
pwsh -NoLogo -NoProfile -File scripts\ritual.ps1
```

Он крутит Dread Sigil loop до отмены через `Ctrl+C`. В WezTerm сочетание `Ctrl+Alt+G` запускает `ritual`, а повторное нажатие отправляет `Ctrl+C` в активный pane. Состояние синхронизируется через WezTerm user var `dotfiles_ritual_active`, поэтому renderer остается PowerShell foreground-процессом, а WezTerm отвечает только за toggle. Ritual использует тот же `Full`/`Compact` layout resolver, что и bootstrap TUI.

### TUI Asset Contract

ASCII/TUI assets хранятся как data files в `ascii-arts`. Анимированные frame assets используют секции:

```text
[frame idle-1]
...

[frame success]
...
```

Правила:

- frame name является стабильным id;
- файл хранится в UTF-8;
- trailing spaces не используются;
- пустые строки внутри frame разрешены;
- renderer сам выравнивает ширину и высоту;
- loop frames должны сохранять один силуэт: одинаковую высоту, контур и позиции основных линий;
- соседние loop frames меняют только небольшие акценты, чтобы анимация не дергалась;
- state frames вроде `exists`, `success` и `failed` могут сильнее менять форму, потому что они показывают завершенный статус;
- ассеты не содержат исполняемый PowerShell.

## setup.ps1

`setup.ps1` - высокоуровневый сценарий для новой машины, где уже есть `git` и `winget`.

Он выполняет:

1. Проверку `git` и `winget`.
2. Установку PowerShell 7 через `winget`, если `pwsh` отсутствует.
3. Перезапуск себя через `pwsh`, если был запущен из Windows PowerShell.
4. `bootstrap.ps1` для выбранного profile.
5. `install.ps1` для live-ссылок и loader-ов.
6. `check.ps1`, если это не `-WhatIf`.

План:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -WhatIf
```

Применение:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
```

Профили и исключения пробрасываются в bootstrap и install:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -Profile Full -ExcludeExtension temperature-monitor
```

`setup.ps1` пробрасывает `-OutputMode` в bootstrap:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -Profile Full -OutputMode Plain
```

## lib/paths.ps1

`lib/paths.ps1` - внутренняя библиотека для вычисления source paths и install targets. Она dot-source'ится из `install.ps1` и `check.ps1`.

Source paths берутся из корневого `dotfiles.paths`, где хранятся только относительные пути внутри репозитория. Это общий path contract для maintenance scripts, PowerShell runtime profile и WezTerm runtime.

Основные функции:

| Функция | Назначение |
| --- | --- |
| `Get-DotfilesRepositoryRoot` | Находит корень репозитория от заданного пути. |
| `Get-DotfilesSourcePaths` | Возвращает пути внутри репозитория: PowerShell, WezTerm, Oh My Posh, media. |
| `Get-DotfilesInstallTargets` | Возвращает пользовательские install targets для текущей машины. |
| `Get-DotfilesPathSet` | Возвращает объект с двумя ветками: `Source` и `Install`. |

Installer/check scripts должны брать пути из `Get-DotfilesPathSet`, а не собирать их вручную через `Join-Path $repoRoot ...`.

## lib/path-contract.ps1

`lib/path-contract.ps1` читает `dotfiles.paths`, валидирует required keys и строит абсолютные source paths от repository root.

Этот helper используется как `scripts/lib/paths.ps1`, так и runtime `powershell/modules/paths.ps1`, чтобы PowerShell-код не держал две копии одного source path contract.

WezTerm не парсит `dotfiles.paths` напрямую. Maintenance adapter `scripts/lib/paths.ps1` генерирует `wezterm/modules/generated/source_paths.lua`, а `wezterm/modules/paths.lua` только читает готовую Lua table и превращает относительные source paths в runtime paths. `check.ps1` проверяет, что generated module синхронизирован с `dotfiles.paths`; `install.ps1` обновляет его перед установкой WezTerm config.

## lib/links.ps1

`lib/links.ps1` - внутренняя библиотека. Она dot-source'ится из `install.ps1` и не предназначена для прямого запуска.

Ее задача - держать в одном месте правила безопасной работы со ссылками, backup-ами и `-WhatIf`.

### Группы Функций

Path helpers:

| Функция | Назначение |
| --- | --- |
| `Resolve-DotfilesFullPath` | Получает full path, даже если путь еще не существует. |
| `Normalize-DotfilesPath` | Приводит путь к сравнимому виду без trailing separators. |
| `Test-DotfilesSamePath` | Сравнивает пути case-insensitive, что важно для Windows. |

Directory helpers:

| Функция | Назначение |
| --- | --- |
| `New-DotfilesDirectory` | Создает директорию, если ее нет. |
| `New-DotfilesParentDirectory` | Создает parent directory для target path. |

Link inspection helpers:

| Функция | Назначение |
| --- | --- |
| `Get-DotfilesLinkInfo` | Возвращает structured info о path и о том, является ли он ссылкой. |
| `Get-DotfilesResolvedLinkTargets` | Разрешает target-ы ссылки, включая относительные. |
| `Test-DotfilesLinkTarget` | Проверяет, указывает ли ссылка на ожидаемый source. |

Backup helpers:

| Функция | Назначение |
| --- | --- |
| `New-DotfilesBackupPath` | Генерирует уникальный timestamped backup path. |
| `Backup-DotfilesPath` | Переносит существующий path в backup. |
| `Copy-DotfilesFileBackup` | Копирует существующий файл в backup. |

Link creation:

| Функция | Назначение |
| --- | --- |
| `New-DotfilesLink` | Создает идемпотентную file/directory link с conflict handling. |
| `New-DotfilesLinkResult` | Создает structured result object для link operations. |

### Политика Создания Ссылок

`New-DotfilesLink` принимает:

- display `Name`;
- repository `Source`;
- machine `Target`;
- `Kind`: `Directory` или `File`.

Для directory links на Windows используется junction. Это снижает требования к правам: обычные symlink-и часто требуют developer mode или elevation.

Для file links и не-Windows окружений используется symbolic link.

Если target уже указывает на source, функция возвращает `exists`.

В режиме `-WhatIf`, если ссылка ещё не существует и была бы создана, функция возвращает `would-link`.

Path inspection errors возвращаются как `error` result с диагностикой в `Detail`.

Если target существует, но не указывает на source:

- без `-Force` возвращается `conflict`;
- с `-Force` target переносится в timestamped backup, затем создается link.

### ShouldProcess Contract

Все функции, которые пишут в файловую систему, используют `SupportsShouldProcess`.

Caller-скрипты должны пробрасывать `-WhatIf` так:

```powershell
New-DotfilesLink -Name 'Example' -Source $source -Target $target -WhatIf:$WhatIfPreference
```

Это правило нужно сохранять для будущих скриптов. Любая операция, которая создает, переносит, копирует, заменяет или удаляет файлы, должна поддерживать `-WhatIf`.

### Structured Results

Installer-style функции должны возвращать objects, а не только писать текст. Так проще добавлять `check.ps1`, `uninstall.ps1` и автоматические проверки.

Install result shape:

```powershell
[pscustomobject]@{
    Name   = 'WezTerm config'
    Status = 'linked'
    Target = 'C:\Users\<User>\.config\wezterm'
    Detail = '...'
}
```

Link result shape:

```powershell
[pscustomobject]@{
    Name   = 'WezTerm config'
    Status = 'exists'
    Source = 'D:\Development\projects\dotfiles\wezterm'
    Target = 'C:\Users\<User>\.config\wezterm'
    Detail = 'Already linked.'
}
```

## runtime/get-cpu-temperature.ps1

`runtime/get-cpu-temperature.ps1` - единый read-only источник CPU temperature sample для проверок и PowerShell publisher-а, который передает sample в WezTerm через `dotfiles_cpu_temperature`.

CLI contract:

```powershell
pwsh -NoLogo -NoProfile -NonInteractive -File scripts\runtime\get-cpu-temperature.ps1
```

Правила:

- stdout содержит только одно округленное значение Celsius, например `72`;
- если sensor provider недоступен, stdout остается пустым, а exit code равен `1`;
- diagnostic details доступны через `-Verbose`;
- скрипт не загружает пользовательский PowerShell profile;
- при dot-source режиме скрипт только объявляет probe functions и не пишет в stdout.

## Будущие Скрипты

Текущая структура рассчитана на добавление:

- отдельных restore/backup-management команд, если понадобится автоматизировать восстановление timestamped backups.

Установку, проверку, удаление и bootstrap зависимостей лучше держать раздельными. Так `install.ps1` остается предсказуемым и безопасным.
