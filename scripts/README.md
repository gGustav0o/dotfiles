# Scripts

Эта директория содержит операционные скрипты для установки и обслуживания terminal dotfiles из репозитория.

Сейчас есть четыре скриптовых артефакта:

- `install.ps1` - публичная точка входа установщика.
- `check.ps1` - read-only проверка репозитория, конфигов и install-state.
- `lib/links.ps1` - внутренняя библиотека для безопасной работы со ссылками, директориями и backup-файлами.
- `runtime/get-cpu-temperature.ps1` - read-only probe температуры CPU для `check.ps1` и WezTerm statusline.

Установщик не ставит внешние программы. Он проверяет наличие зависимостей, создает live-ссылки на репозиторий и добавляет managed loader в текущий PowerShell profile.

## Быстрый Старт

Сначала всегда посмотри план установки:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf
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
- `wezterm/modules/paths.lua` является runtime WezTerm adapter-ом поверх `dotfiles.paths`.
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

`powershell\Microsoft.PowerShell_profile.ps1` загружает профиль как набор небольших модулей из `powershell\modules`.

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

Обязательные команды:

| Имя | Зачем нужно |
| --- | --- |
| `pwsh` | PowerShell 7 для профиля и скриптов. |
| `wezterm` | Терминал, который загружает конфиг. |
| `oh-my-posh` | Prompt renderer для темы. |

Опциональные команды и модули:

| Имя | Зачем нужно |
| --- | --- |
| `rg` | Быстрый поиск, используется helper-функциями профиля. |
| `eza` | Улучшенные `ls`/`ll`/`la` aliases. |
| `nano` | Fallback-редактор для `edit-profile` и `edit-wezterm`, если `$env:EDITOR` и `$env:VISUAL` не заданы. На Windows после него используется `notepad`. |
| `PSReadLine` | История, completion, readline-настройки. |
| `Terminal-Icons` | Иконки файлов и директорий в shell output. |

Если обязательная зависимость отсутствует, установщик завершится с кодом `1`.

Если отсутствует опциональная зависимость, она будет показана как `optional-missing`, но установка не блокируется.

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

### Ручной Откат

Пока отдельного `uninstall.ps1` нет.

Ручной rollback:

1. Удалить `$HOME\.config\wezterm`, если это ссылка, созданная установщиком.
2. Если был создан backup старого WezTerm config, восстановить его из `.backup-YYYYMMDD-HHMMSS`.
3. Удалить `$HOME\.config\oh-my-posh`, если это ссылка, созданная установщиком.
4. Если был создан backup старого Oh My Posh config, восстановить его из `.backup-YYYYMMDD-HHMMSS`.
5. В `$PROFILE.CurrentUserCurrentHost` удалить блок между маркерами:

```powershell
# >>> dotfiles managed profile loader >>>
# <<< dotfiles managed profile loader <<<
```

Если установщик создавал backup профиля, путь к backup-файлу будет напечатан в `Install results`.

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
| `CPU temperature sensor` | Для statusline доступен CPU temperature provider через общий probe `scripts\runtime\get-cpu-temperature.ps1`. На Windows проверяются LibreHardwareMonitor/OpenHardwareMonitor WMI, LibreHardwareMonitor Remote Web Server на `127.0.0.1:8085`, и `MSAcpi_ThermalZoneTemperature`. На Linux проверяются CPU thermal zones из `/sys/class/thermal`. |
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

`lib/path-contract.ps1` читает `dotfiles.paths` и строит абсолютные source paths от repository root.

Этот helper используется как `scripts/lib/paths.ps1`, так и runtime `powershell/modules/paths.ps1`, чтобы PowerShell-код не держал две копии одного source path contract.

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

`runtime/get-cpu-temperature.ps1` - единый read-only источник CPU temperature sample для проверок и WezTerm statusline.

CLI contract:

```powershell
pwsh -NoLogo -NoProfile -NonInteractive -File scripts\runtime\get-cpu-temperature.ps1
```

Правила:

- stdout содержит только одно округленное значение Celsius, например `72`;
- если sensor provider недоступен, stdout остается пустым, а exit code равен `1`;
- diagnostic details доступны через `-Verbose`;
- скрипт не загружает пользовательский PowerShell profile.

## Будущие Скрипты

Текущая структура рассчитана на добавление:

- `uninstall.ps1` - удаление только тех ссылок и managed loader blocks, которые создал этот репозиторий.
- `bootstrap.ps1` - установка внешних программ через package manager, отдельно от безопасной установки dotfiles.

Установку, проверку, удаление и bootstrap зависимостей лучше держать раздельными. Так `install.ps1` остается предсказуемым и безопасным.
