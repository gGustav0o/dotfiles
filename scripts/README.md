# Scripts

Эта директория содержит операционные скрипты для установки и обслуживания terminal dotfiles из репозитория.

Сейчас есть два скриптовых артефакта:

- `install.ps1` - публичная точка входа установщика.
- `lib/links.ps1` - внутренняя библиотека для безопасной работы со ссылками, директориями и backup-файлами.

Установщик не ставит внешние программы. Он проверяет наличие зависимостей, создает live-ссылки на репозиторий и добавляет managed loader в текущий PowerShell profile.

## Быстрый Старт

Сначала всегда посмотри план установки:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf
```

Установить все управляемые конфиги, заменив конфликтующие цели после backup:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force
```

Установить только linked-директории WezTerm и Oh My Posh, не трогая PowerShell profile:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force -SkipPowerShellProfile
```

`-NoProfile` важен: так текущий пользовательский профиль не влияет на поведение установщика.

## install.ps1

`install.ps1` устанавливает репозиторий как live dotfiles. Вместо копирования конфигов он связывает стандартные пользовательские пути с директориями репозитория. После этого изменения в репозитории можно проверять сразу, без повторной установки.

### Что Устанавливается

| Компонент | Источник в репозитории | Цель на машине |
| --- | --- | --- |
| WezTerm | `wezterm` | `$HOME\.config\wezterm` |
| Oh My Posh | `oh-my-posh` | `$HOME\.config\oh-my-posh` |
| PowerShell profile loader | `powershell\Microsoft.PowerShell_profile.ps1` | `$PROFILE.CurrentUserCurrentHost` |

WezTerm линкуется всей директорией. Это принципиально: `wezterm\wezterm.lua` загружает Lua-модули из `wezterm\modules` через `wezterm.config_dir`.

Oh My Posh тоже линкуется всей директорией. PowerShell profile ожидает тему по пути `$HOME\.config\oh-my-posh\obsidian-violet-compact.omp.json`.

PowerShell profile не заменяется symlink-ом. Установщик добавляет в существующий профиль managed loader block:

```powershell
# >>> dotfiles managed profile loader >>>
# This block is managed by dotfiles/scripts/install.ps1.
. 'D:\Development\projects\dotfiles\powershell\Microsoft.PowerShell_profile.ps1'
# <<< dotfiles managed profile loader <<<
```

Это оставляет возможность хранить локальные настройки в пользовательском профиле и одновременно грузить профиль из репозитория.

### Параметры

#### `-WhatIf`

Показывает файловые операции, которые были бы выполнены, но ничего не меняет.

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf
```

Даже в режиме `-WhatIf` скрипт может завершиться с кодом `1`, если обнаружит реальный конфликт, который без `-Force` заблокировал бы установку.

#### `-Force`

Разрешает замену конфликтующих целей.

Для linked-директорий существующая цель переносится в timestamped backup:

```text
C:\Users\<User>\.config\oh-my-posh.backup-YYYYMMDD-HHMMSS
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
| `PSReadLine` | История, completion, readline-настройки. |
| `Terminal-Icons` | Иконки файлов и директорий в shell output. |

Если обязательная зависимость отсутствует, установщик завершится с кодом `1`.

Если отсутствует опциональная зависимость, она будет показана как `optional-missing`, но установка не блокируется.

### Статусы Установки

Таблица `Install results` показывает одну строку на управляемый компонент.

| Статус | Значение |
| --- | --- |
| `linked` | Ссылка создана или была бы создана в режиме `-WhatIf`. |
| `exists` | Цель уже находится в нужном состоянии. |
| `created` | Создан новый PowerShell profile loader file. |
| `updated` | Loader block добавлен или обновлен. |
| `skipped` | Операция пропущена явно, например через `-SkipPowerShellProfile`. |
| `conflict` | Цель существует и не указывает на этот репозиторий. |
| `missing-source` | Ожидаемый source path в репозитории отсутствует. |
| `invalid-source` | Source существует, но имеет неправильный тип: файл вместо директории или наоборот. |

`conflict` - это защитное поведение. Перед `-Force` нужно проверить target path и убедиться, что backup-and-replace ожидаем.

### Exit Codes

| Код | Значение |
| --- | --- |
| `0` | Блокирующих проблем нет. |
| `1` | Отсутствует обязательная зависимость или обнаружен конфликт установки. |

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

## Будущие Скрипты

Текущая структура рассчитана на добавление:

- `check.ps1` - проверка linked config, PowerShell parse, WezTerm config и Oh My Posh config.
- `uninstall.ps1` - удаление только тех ссылок и managed loader blocks, которые создал этот репозиторий.
- `bootstrap.ps1` - установка внешних программ через package manager, отдельно от безопасной установки dotfiles.

Установку, проверку, удаление и bootstrap зависимостей лучше держать раздельными. Так `install.ps1` остается предсказуемым и безопасным.