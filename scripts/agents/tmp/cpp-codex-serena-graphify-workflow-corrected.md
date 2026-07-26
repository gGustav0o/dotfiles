# Подготовка C++/CMake-репозитория к длительной работе с Codex, Serena и Graphify

> **Среда:** Windows 11, PowerShell 7, Visual Studio 2026 Developer PowerShell, MSVC, CMake, Ninja, vcpkg, C++20, без Qt.  
> **Репозиторий:** `timetable-transit-assigment`.  
> **Цель:** один раз подготовить воспроизводимую модель проекта, после чего агент получает контекст адресно — через memories, граф и C++-символы — вместо постоянных `rg`, обходов дерева и повторного чтения файлов целиком.

---



---

# 1. Архитектура рабочего контекста

Используются четыре уровня информации.

```text
AGENTS.md
    Короткие постоянные правила работы
        ↓
.serena/memories/
    Устойчивая сжатая модель проекта
        ↓
graphify-out/graph.json
    Структурный индекс подсистем и связей
        ↓
Serena + clangd + compile_commands.json
    Точная C++-семантика и symbol-level навигация
```

Порядок извлечения информации:

```text
memory
  → scoped Graphify query
  → Serena symbol overview
  → definition / references / callers
  → body конкретного символа
  → фрагмент файла
  → полный файл
  → rg fallback
```

Основной принцип:

> Полный репозиторий индексируется инструментами, но не загружается в контекст модели.

---

# 2. Назначение инструментов

| Инструмент | Основная роль |
|---|---|
| `compile_commands.json` | фактические команды компиляции каждого `.cpp` |
| clangd | семантический индекс C++ |
| Serena | symbol-level доступ к clangd и долговременные Markdown-memories |
| Graphify | быстрый выбор нужной подсистемы и маршрута по графу |
| Codex | планирование, изменение кода, сборка и проверка |
| `git diff` | фактическая область текущих изменений |
| `rg` | строки, макросы, CMake, конфиги и fallback |
| code-review-graph | отдельный режим анализа большого diff и blast radius |

Graphify и Serena не взаимозаменяемы:

```text
Graphify:
    "Скорее всего, задача относится к этим подсистемам и сущностям."

Serena / clangd:
    "Вот точное определение, overload, references и вызывающие символы."
```

---

# 3. Требуемые компоненты

## 3.1. Visual Studio C++ toolchain

В Visual Studio Installer должен быть установлен workload:

```text
Desktop development with C++
```

Минимально необходимы:

- MSVC x64/x86 build tools;
- Windows SDK;
- стандартная библиотека C++;
- CMake и Ninja могут быть установлены отдельно.

## 3.2. Проверка CLI-инструментов

Откройте:

```text
Visual Studio 2026 Developer PowerShell
```

Проверьте:

```powershell
git --version
cmake --version
ninja --version
cl
link
uv --version
codex --version
vcpkg version
```

Для `cl` нормален вывод вида:

```text
Microsoft (R) C/C++ Optimizing Compiler Version 19.xx...
```

Ошибка о том, что не указан исходный файл, означает, что `cl.exe` найден и запускается.

Проверьте developer-окружение:

```powershell
$env:VSCMD_VER
(Get-Command cl).Source
(Get-Command link).Source
```

Если `cl` не найден, не продолжайте конфигурацию CMake.

---

# 4. Работа из обычного PowerShell или WezTerm

Отдельное окно Developer PowerShell необязательно. Окружение Visual Studio можно импортировать в текущую вкладку PowerShell.

```powershell
$VsWhere = Join-Path `
    ${env:ProgramFiles(x86)} `
    "Microsoft Visual Studio\Installer\vswhere.exe"

$VsPath = & $VsWhere `
    -latest `
    -products * `
    -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
    -property installationPath

if (-not $VsPath) {
    throw "Не найдена Visual Studio с MSVC C++ workload."
}

$DevShell = Join-Path `
    $VsPath `
    "Common7\Tools\Launch-VsDevShell.ps1"

& $DevShell `
    -Arch amd64 `
    -HostArch amd64 `
    -SkipAutomaticLocation
```

Проверка:

```powershell
$env:VSCMD_VER
(Get-Command cl).Source
(Get-Command link).Source
```

Не следует просто указывать `CMAKE_CXX_COMPILER` на `cl.exe` из обычного PowerShell: кроме компилятора нужны согласованные переменные `PATH`, `INCLUDE`, `LIB`, `LIBPATH` и Windows SDK.

---

# 5. Настройка vcpkg

В репозитории уже есть `vcpkg.json` с прямыми зависимостями:

```json
{
  "dependencies": [
    "tl-expected",
    "fmt",
    "boost-container",
    "boost-unordered",
    "boost-range",
    "boost-graph",
    "eigen3",
    "boost-circular-buffer",
    "vincentlaucsb-csv-parser",
    "xlsxio",
    "pegtl",
    "ftxui",
    "spdlog",
    "gtest"
  ]
}
```

`builtin-baseline` фиксирует состояние builtin registry. Не изменяйте baseline без отдельного решения об обновлении зависимостей.

## 5.1. Найти vcpkg

```powershell
Get-Command vcpkg -ErrorAction Stop
$env:VCPKG_ROOT
```

Если `VCPKG_ROOT` уже задан:

```powershell
$VcpkgRoot = $env:VCPKG_ROOT
```

Иначе попробуйте получить каталог по исполняемому файлу:

```powershell
$VcpkgExe = (Get-Command vcpkg -ErrorAction Stop).Source
$VcpkgRoot = Split-Path $VcpkgExe -Parent
```

Проверьте toolchain:

```powershell
$VcpkgToolchain = Join-Path `
    $VcpkgRoot `
    "scripts\buildsystems\vcpkg.cmake"

$VcpkgRoot
$VcpkgToolchain
Test-Path $VcpkgToolchain
```

Ожидается:

```text
True
```

## 5.2. Сохранить `VCPKG_ROOT`

Для текущей сессии:

```powershell
$env:VCPKG_ROOT = $VcpkgRoot
```

Для будущих терминалов:

```powershell
[Environment]::SetEnvironmentVariable(
    "VCPKG_ROOT",
    $VcpkgRoot,
    "User"
)
```

После этого откройте новый терминал либо задайте переменную и в текущей сессии.

## 5.3. Если vcpkg не установлен

Пример отдельной установки:

```powershell
New-Item `
    -ItemType Directory `
    -Force `
    D:\Development\tools |
    Out-Null

cd D:\Development\tools

git clone https://github.com/microsoft/vcpkg.git
cd .\vcpkg

.\bootstrap-vcpkg.bat
```

Для текущей сессии:

```powershell
$env:VCPKG_ROOT = "D:\Development\tools\vcpkg"
$env:PATH = "$env:VCPKG_ROOT;$env:PATH"
```

Проверка:

```powershell
vcpkg version

Test-Path `
    "$env:VCPKG_ROOT\scripts\buildsystems\vcpkg.cmake"
```

---

# 6. Что такое `compile_commands.json`

`compile_commands.json` — JSON-база реальных команд компиляции. Для каждого `.cpp` там хранится примерно следующее:

```json
{
  "directory": "D:/Development/projects/timetable-transit-assigment/build/code-intel",
  "command": "cl.exe /std:c++20 /I... /D... /c D:/.../src/main.cpp",
  "file": "D:/.../src/main.cpp"
}
```

clangd получает из неё:

- C++ standard;
- include directories;
- preprocessor definitions;
- compiler flags;
- target-specific настройки;
- рабочую директорию;
- путь к исходному файлу;
- настройки vcpkg-зависимостей.

Без этой базы clangd вынужден угадывать параметры. Для данного проекта это приводит к отсутствующим Boost, FTXUI, xlsxio, mathfp и другим заголовкам, а также к неполным cross-file references.

## 6.1. Почему используется Ninja

`CMAKE_EXPORT_COMPILE_COMMANDS` поддерживается генераторами Ninja и Makefiles. Обычная Visual Studio solution может использоваться параллельно:

```text
build/vs/          обычная Visual Studio-сборка
build/code-intel/  Ninja + MSVC для clangd и Serena
```

---

# 7. Первая корректная конфигурация проекта

Все команды этого раздела выполняются из:

```text
Visual Studio 2026 Developer PowerShell
```

или из PowerShell, куда импортирован `Launch-VsDevShell.ps1`.

Перейдите в корень:

```powershell
cd D:\Development\projects\timetable-transit-assigment
```

Проверьте инструменты:

```powershell
Get-Command cmake
Get-Command ninja
Get-Command cl
Get-Command link
Get-Command vcpkg

Test-Path `
    "$env:VCPKG_ROOT\scripts\buildsystems\vcpkg.cmake"
```

## 7.1. Удалить старый cache

Toolchain, генератор и компилятор фиксируются при первой конфигурации build tree. После предыдущего запуска без MSVC или без vcpkg каталог необходимо удалить:

```powershell
Remove-Item `
    .\build\code-intel `
    -Recurse `
    -Force `
    -ErrorAction Ignore
```

## 7.2. Правильная команда CMake

```powershell
cmake `
    -S . `
    -B build/code-intel `
    -G Ninja `
    -DCMAKE_BUILD_TYPE=Debug `
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON `
    -DTIMETABLE_BUILD_TESTS=ON `
    -DCMAKE_TOOLCHAIN_FILE="$env:VCPKG_ROOT/scripts/buildsystems/vcpkg.cmake" `
    -DVCPKG_TARGET_TRIPLET=x64-windows
```

Критичные параметры:

```text
-G Ninja
    Генерирует Ninja build и compile_commands.json.

-DCMAKE_BUILD_TYPE=Debug
    Конфигурация single-config generator.

-DCMAKE_EXPORT_COMPILE_COMMANDS=ON
    Включает compilation database.

-DTIMETABLE_BUILD_TESTS=ON
    Реальная опция этого проекта.

-DCMAKE_TOOLCHAIN_FILE=...
    Подключает vcpkg до project() и find_package().

-DVCPKG_TARGET_TRIPLET=x64-windows
    64-битные динамические Windows-пакеты.
```

Не использовать вместо проектной опции:

```powershell
-DBUILD_TESTING=ON
```

Она не управляет блоком:

```cmake
if(TIMETABLE_BUILD_TESTS)
  enable_testing()
  find_package(GTest CONFIG REQUIRED)
  add_subdirectory(tests)
endif()
```

## 7.3. Что должно произойти

vcpkg toolchain обнаружит корневой `vcpkg.json` и восстановит зависимости manifest mode. В логе ожидаются сообщения об установке или использовании пакетов.

Затем CMake должен пройти вызовы:

```cmake
find_package(tl-expected CONFIG REQUIRED)
find_package(...)
```

Если снова возникает:

```text
Could not find a package configuration file provided by "tl-expected"
```

почти наверняка:

1. `CMAKE_TOOLCHAIN_FILE` не был передан;
2. путь к toolchain неверен;
3. старый `CMakeCache.txt` создан без vcpkg;
4. команда выполняется не из корня с `vcpkg.json`;
5. используется другой build tree.

---

# 8. Сборка и тесты

После успешной конфигурации:

```powershell
cmake `
    --build build/code-intel `
    --parallel
```

Запуск тестов:

```powershell
ctest `
    --test-dir build/code-intel `
    --output-on-failure
```

Для быстрой проверки только конкретного target:

```powershell
cmake `
    --build build/code-intel `
    --target timetable-transit-assigment `
    --parallel
```

Список targets:

```powershell
cmake `
    --build build/code-intel `
    --target help
```

---

# 9. Проверка и публикация compilation database

После успешного configure:

```powershell
Test-Path `
    .\build\code-intel\compile_commands.json
```

Ожидается:

```text
True
```

Скопируйте файл в корень, где его ожидает Serena:

```powershell
Copy-Item `
    .\build\code-intel\compile_commands.json `
    .\compile_commands.json `
    -Force
```

## 9.1. Проверить размер базы

```powershell
$Database = Get-Content `
    .\compile_commands.json `
    -Raw |
    ConvertFrom-Json

$Database.Count
```

## 9.2. Посмотреть первую команду

```powershell
$Database |
    Select-Object -First 1 |
    Format-List directory, file, command, arguments
```

Команда должна содержать:

- `cl.exe`;
- `/std:c++20`;
- include-путь проекта;
- include-пути `vcpkg_installed`;
- project-specific definitions.

## 9.3. Проверить конкретный файл

```powershell
$Database |
    Where-Object {
        $_.file -like "*src\main.cpp" -or
        $_.file -like "*src/main.cpp"
    } |
    Format-List directory, file, command, arguments
```

## 9.4. Проверить наличие исходников проекта

```powershell
$DatabaseFiles = $Database |
    ForEach-Object {
        if ([System.IO.Path]::IsPathRooted($_.file)) {
            [System.IO.Path]::GetFullPath($_.file)
        }
        else {
            [System.IO.Path]::GetFullPath(
                (Join-Path $_.directory $_.file)
            )
        }
    } |
    Sort-Object -Unique

$SourceFiles = Get-ChildItem `
    -Path .\src, .\tests `
    -Recurse `
    -File `
    -Include *.cpp, *.cc, *.cxx `
    -ErrorAction Ignore |
    ForEach-Object {
        $_.FullName
    }

$Missing = $SourceFiles |
    Where-Object {
        $_ -notin $DatabaseFiles
    }

$Missing
```

Пустой вывод означает, что все найденные `.cpp` вошли в базу.

---

# 10. Рекомендуемый `CMakePresets.json`

Чтобы не повторять длинную команду, добавьте или объедините с существующим `CMakePresets.json`:

```json
{
  "version": 3,
  "cmakeMinimumRequired": {
    "major": 3,
    "minor": 20,
    "patch": 0
  },
  "configurePresets": [
    {
      "name": "code-intel",
      "displayName": "Code intelligence: MSVC + Ninja + vcpkg",
      "generator": "Ninja",
      "binaryDir": "${sourceDir}/build/code-intel",
      "cacheVariables": {
        "CMAKE_BUILD_TYPE": "Debug",
        "CMAKE_EXPORT_COMPILE_COMMANDS": "ON",
        "TIMETABLE_BUILD_TESTS": "ON",
        "CMAKE_TOOLCHAIN_FILE": "$env{VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake",
        "VCPKG_TARGET_TRIPLET": "x64-windows"
      }
    }
  ],
  "buildPresets": [
    {
      "name": "code-intel",
      "configurePreset": "code-intel"
    }
  ],
  "testPresets": [
    {
      "name": "code-intel",
      "configurePreset": "code-intel",
      "output": {
        "outputOnFailure": true
      }
    }
  ]
}
```

Проверка переменной:

```powershell
$env:VCPKG_ROOT

Test-Path `
    "$env:VCPKG_ROOT\scripts\buildsystems\vcpkg.cmake"
```

Первая конфигурация после изменения generator или toolchain:

```powershell
Remove-Item `
    .\build\code-intel `
    -Recurse `
    -Force `
    -ErrorAction Ignore

cmake --preset code-intel
```

Сборка и тесты:

```powershell
cmake --build --preset code-intel --parallel
ctest --preset code-intel
```

Копирование базы:

```powershell
Copy-Item `
    .\build\code-intel\compile_commands.json `
    .\compile_commands.json `
    -Force
```

---

# 11. Автоматизирующий PowerShell-скрипт

Создайте:

```text
scripts/refresh-code-intel.ps1
```

```powershell
[CmdletBinding()]
param(
    [switch] $Clean,
    [switch] $SkipBuild,
    [switch] $SkipTests,
    [switch] $SkipSerenaIndex
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepositoryRoot = Split-Path -Parent $PSScriptRoot
$BuildDirectory = Join-Path $RepositoryRoot "build\code-intel"
$GeneratedDatabase = Join-Path `
    $BuildDirectory `
    "compile_commands.json"
$RootDatabase = Join-Path `
    $RepositoryRoot `
    "compile_commands.json"

function Require-Command {
    param([Parameter(Mandatory)][string] $Name)

    if (-not (Get-Command $Name -ErrorAction Ignore)) {
        throw "Не найдена команда: $Name"
    }
}

Require-Command cmake
Require-Command ninja
Require-Command cl
Require-Command link
Require-Command vcpkg

if (-not $env:VCPKG_ROOT) {
    throw "Переменная VCPKG_ROOT не задана."
}

$VcpkgToolchain = Join-Path `
    $env:VCPKG_ROOT `
    "scripts\buildsystems\vcpkg.cmake"

if (-not (Test-Path $VcpkgToolchain)) {
    throw "Не найден vcpkg toolchain: $VcpkgToolchain"
}

Push-Location $RepositoryRoot

try {
    if ($Clean) {
        Remove-Item `
            $BuildDirectory `
            -Recurse `
            -Force `
            -ErrorAction Ignore
    }

    cmake --preset code-intel

    if ($LASTEXITCODE -ne 0) {
        throw "CMake configure failed: $LASTEXITCODE"
    }

    if (-not $SkipBuild) {
        cmake `
            --build `
            --preset code-intel `
            --parallel

        if ($LASTEXITCODE -ne 0) {
            throw "Build failed: $LASTEXITCODE"
        }
    }

    if (-not $SkipTests) {
        ctest --preset code-intel

        if ($LASTEXITCODE -ne 0) {
            throw "Tests failed: $LASTEXITCODE"
        }
    }

    if (-not (Test-Path $GeneratedDatabase)) {
        throw "Не создана compilation database: $GeneratedDatabase"
    }

    Copy-Item `
        $GeneratedDatabase `
        $RootDatabase `
        -Force

    $Database = Get-Content `
        $RootDatabase `
        -Raw |
        ConvertFrom-Json

    if ($Database.Count -eq 0) {
        throw "Compilation database пуста."
    }

    Write-Host "Compilation database обновлена:"
    Write-Host "  $RootDatabase"
    Write-Host "Translation units: $($Database.Count)"

    if (-not $SkipSerenaIndex) {
        Require-Command serena

        serena project index

        if ($LASTEXITCODE -ne 0) {
            throw "Serena indexing failed: $LASTEXITCODE"
        }
    }
}
finally {
    Pop-Location
}
```

Первый запуск:

```powershell
.\scripts\refresh-code-intel.ps1 `
    -Clean
```

Быстрое обновление только CMake-модели и базы:

```powershell
.\scripts\refresh-code-intel.ps1 `
    -SkipBuild `
    -SkipTests `
    -SkipSerenaIndex
```

После существенного изменения CMake или vcpkg:

```powershell
.\scripts\refresh-code-intel.ps1 `
    -Clean
```

---

# 12. Установка и настройка Serena

## 12.1. Установка

```powershell
uv tool install `
    -p 3.13 `
    serena-agent

serena init
serena --version
```

Обновление:

```powershell
uv tool upgrade serena-agent
```

## 12.2. Создание проекта Serena

Находясь в корне:

```powershell
serena project create --index
```

Если `.serena/project.yml` уже существует:

```powershell
serena project index
```

Проверка:

```powershell
serena project health-check
```

Для C++ ожидается:

```text
repository/
├── compile_commands.json
└── .serena/
    └── project.yml
```

Serena использует clangd по умолчанию и при необходимости создаёт нормализованную копию compilation database:

```text
.serena/compile_commands.json
```

## 12.3. Когда повторять `serena project index`

Не после каждого изменения.

Повторять после:

- изменения `compile_commands.json`;
- смены C++ standard;
- изменения include paths или definitions;
- смены toolchain/triplet;
- массового добавления или перемещения файлов;
- крупного rebase;
- неполных cross-file references.

При обычном редактировании Serena и clangd обновляют индекс автоматически.

---

# 13. Конфигурация Serena в Codex

Откройте:

```powershell
nano $HOME\.codex\config.toml
```

Полноценная секция:

```toml
[mcp_servers.serena]
command = "serena"
args = [
    "start-mcp-server",
    "--project-from-cwd",
    "--context=codex"
]
startup_timeout_sec = 60
enabled = false
```

Не создавайте пустую секцию:

```toml
[mcp_servers.some-server]
enabled = false
```

Каждый MCP-сервер должен иметь транспорт:

- `command` для stdio;
- либо `url` для HTTP.

Если Codex не находит Serena:

```powershell
(Get-Command serena).Source
```

Замените:

```toml
command = "serena"
```

на абсолютный путь, например:

```toml
command = 'C:\Users\Kurai\.local\bin\serena.exe'
```

Проверка конфигурации:

```powershell
codex mcp list
```

---

# 14. Профили Codex

Профиль — overlay над:

```text
~/.codex/config.toml
```

## 14.1. Основной профиль `repo`

Создайте:

```powershell
nano $HOME\.codex\repo.config.toml
```

```toml
[mcp_servers.serena]
enabled = true

[mcp_servers.code-review-graph]
enabled = false
```

Запуск:

```powershell
codex --profile repo
```

Использовать для:

- onboarding;
- изучения архитектуры;
- обычной разработки;
- symbol-level навигации;
- рефакторинга;
- сборки и тестирования.

## 14.2. Профиль `review`

Если `code-review-graph` установлен и описан в базовом `config.toml`, создайте:

```powershell
nano $HOME\.codex\review.config.toml
```

```toml
[mcp_servers.serena]
enabled = true

[mcp_servers.code-review-graph]
enabled = true
```

Запуск:

```powershell
codex --profile review
```

Использовать только для:

- ревью крупного diff;
- blast-radius analysis;
- определения затронутых тестов;
- анализа ветки перед merge.

## 14.3. PowerShell-функции

Добавьте в `$PROFILE`:

```powershell
function cdx {
    codex --profile repo @args
}

function cdx-review {
    codex --profile review @args
}
```

Перезагрузите:

```powershell
. $PROFILE
```

Использование:

```powershell
cdx
cdx-review
```

---

# 15. Установка Graphify для проекта

## 15.1. CLI

```powershell
uv tool install graphifyy
graphify --version
```

Обновление:

```powershell
uv tool upgrade graphifyy
```

## 15.2. `.graphifyignore`

Создайте в корне:

```gitignore
# Build products
build/
out/
cmake-build-*/
CMakeFiles/
Testing/
vcpkg_installed/

# Tool state and generated indices
graphify-out/
compile_commands.json
.serena/cache/
.serena/logs/
.code-review-graph/

# VCS and editor internals
.git/
.vs/

# Third-party code, только если это действительно vendor code
third_party/
vendor/
external/

# Generated sources
*.generated.cpp
*.generated.hpp
*.generated.h
```

Не исключайте:

```text
libs/mathfp/
```

если это часть разрабатываемого проекта, а не внешняя неизменяемая зависимость.

## 15.3. Первичный локальный граф

```powershell
graphify extract . --code-only
```

Этот режим:

- парсит код локально через Tree-sitter;
- не требует LLM API;
- не отправляет исходники модели;
- пропускает PDF и документы, которым нужен semantic pass.

Ожидается:

```text
graphify-out/
├── graph.html
├── GRAPH_REPORT.md
└── graph.json
```

Проверка:

```powershell
Test-Path `
    .\graphify-out\graph.json
```

Открыть HTML:

```powershell
Start-Process `
    .\graphify-out\graph.html
```

## 15.4. Project-scoped интеграция Codex

После создания графа:

```powershell
graphify codex install --project
```

Команда может обновить:

```text
AGENTS.md
.codex/hooks.json
.agents/skills/...
```

Проверьте:

```powershell
git status --short

git diff -- `
    AGENTS.md `
    .codex `
    .agents
```

Graphify не нужно добавлять как постоянный MCP-сервер. Codex получает инструкции и hook, а запросы выполняются через CLI.

## 15.5. Scoped queries

```powershell
graphify query `
    "Какие подсистемы участвуют в поиске маршрутов?"
```

```powershell
graphify explain `
    "pipeline"
```

```powershell
graphify path `
    "preprocessed_network" `
    "output_assembly"
```

Не читать целиком:

```text
graphify-out/graph.json
```

И не использовать `GRAPH_REPORT.md` для каждой локальной задачи.

## 15.6. Обновление графа

Проверка актуальности:

```powershell
graphify check-update .
```

Инкрементальное обновление:

```powershell
graphify update .
```

После крупных удалений и перемещений:

```powershell
graphify update . --force
```

Не обновлять граф после каждой строки. Практичные точки:

- завершено логическое изменение;
- выполнен commit;
- произошёл merge/rebase;
- начинается новая крупная задача.

---

# 16. Политика Git для сгенерированных файлов

Для локального персонального использования рекомендуется добавить в `.gitignore`:

```gitignore
/build/
/compile_commands.json
/graphify-out/
/vcpkg_installed/
/.serena/compile_commands.json
```

При этом можно коммитить:

```text
CMakePresets.json
scripts/refresh-code-intel.ps1
AGENTS.md
.serena/project.yml
.serena/memories/
.graphifyignore
.codex/hooks.json
.agents/skills/
```

Если команда хочет разделять готовый Graphify-граф между разработчиками, `graphify-out/` можно коммитить. Это отдельное решение; не смешивайте две политики.

---

# 17. `AGENTS.md`: минимальный постоянный протокол

`AGENTS.md` загружается в каждую сессию. Он должен описывать процесс, а не пересказывать весь проект.

```markdown
## Repository context protocol

- Start with Serena project memories; read only memories relevant to the task.
- For broad architecture or subsystem discovery, run a scoped Graphify query first.
- Treat Graphify as a routing map, not authoritative C++ semantics.
- Verify exact definitions, references, callers, inheritance, templates, and overloads with Serena/clangd.
- Prefer symbol overviews and individual symbol bodies over complete-file reads.
- Do not read `graphify-out/graph.json` in full.
- Use `rg` primarily for literals, macros, CMake/config files, generated code, or when semantic tools cannot answer.
- Do not reread an unchanged file without identifying the missing information.
- Before editing, identify the minimal set of affected symbols.
- After editing, inspect `git diff` and run the narrowest relevant build/tests.
- Update Serena memories only when durable architecture, invariants, conventions, or build procedures change.
- If CMake or dependencies change, refresh `compile_commands.json` before relying on cross-file references.
```

Если `graphify codex install --project` добавил похожий блок, объедините тексты без дублирования.

---

# 18. Первичный onboarding репозитория

## 18.1. Подготовить чистое состояние

```powershell
git status --short
```

Желательно получить пустой вывод.

Если изменения незавершённые:

```powershell
git stash push `
    -u `
    -m "before agent onboarding"
```

## 18.2. Проверить индексы

```powershell
Test-Path .\compile_commands.json
Test-Path .\graphify-out\graph.json

serena project health-check
```

## 18.3. Запустить Codex

```powershell
codex --profile repo
```

В Codex:

```text
/mcp
```

Serena должна быть подключена.

## 18.4. Prompt первичного onboarding

```text
Это первичный onboarding C++-репозитория для длительной дальнейшей работы.
Исходный код не изменяй.

Работай как с многоуровневым индексом, а не перечитывай репозиторий целиком.

1. Активируй текущий проект Serena и прочитай initial instructions.
2. Выполни Serena onboarding, если project memories ещё не созданы.
3. Для определения подсистем и ключевых сущностей сначала используй
   scoped Graphify queries.
4. Проверяй существенные C++-связи через Serena/clangd.
5. Не читай файлы целиком, если достаточно symbol overview,
   signature, definition, references или тела отдельного символа.
6. Не используй широкий rg для C++-символов, пока Serena способна
   дать точный ответ.
7. Создай компактные memories:
   - core
   - architecture
   - build-and-test
   - conventions
   - invariants
8. В memories записывай только устойчивые факты и ссылки на основные
   пути/символы. Не копируй большие фрагменты исходников.
9. Отделяй подтверждённые факты от предположений.
10. В конце перечисли неизвестные и неоднозначные места.
```

## 18.5. Проверить memories

```powershell
Get-ChildItem `
    .\.serena\memories `
    -Recurse
```

Проверка ссылок:

```powershell
serena memories check
```

Просмотрите:

```text
.serena/memories/memory_maintenance.md
.serena/memories/core.md
.serena/memories/architecture.md
.serena/memories/build-and-test.md
.serena/memories/invariants.md
```

Удалите:

- недоказанные утверждения;
- большие пересказы исходников;
- временные детали;
- дублирование.

После onboarding начните новую сессию:

```powershell
codex --profile repo
```

Onboarding намеренно читает больше обычного и может заполнить контекст. Устойчивые сведения уже сохранены в memories.

---

# 19. Рекомендуемая структура memories

```text
.serena/memories/
├── memory_maintenance.md
├── core.md
├── architecture.md
├── build-and-test.md
├── conventions.md
├── invariants.md
└── current-task.md
```

## 19.1. `core.md`

Содержит только индекс проекта:

```markdown
# Project core

## Purpose

Краткое назначение проекта.

## Main subsystems

- CLI/application
- input and infrastructure
- preprocessing
- assignment pipeline
- search
- split/allocation
- output projections

## Main entry points

- `main`
- application startup
- assignment execution entry point

## Related memories

- `mem:architecture`
- `mem:build-and-test`
- `mem:conventions`
- `mem:invariants`
```

## 19.2. `architecture.md`

Хранит:

- границы подсистем;
- направления зависимостей;
- основные data flows;
- публичные интерфейсы;
- осознанные архитектурные компромиссы.

Не хранит списки каждой функции.

## 19.3. `build-and-test.md`

Хранит:

- Developer PowerShell requirement;
- CMake preset;
- vcpkg toolchain;
- target names;
- команды тестов;
- важные CMake options.

## 19.4. `invariants.md`

Наиболее ценный тип памяти:

- доменные инварианты;
- единицы измерения;
- стабильность идентификаторов;
- допустимые переходы состояний;
- границы core/infra/UI;
- условия корректности алгоритма.

## 19.5. `current-task.md`

Временная память:

```markdown
# Current task

## Goal

...

## Relevant memories

...

## Relevant symbols

...

## Decisions

...

## Files changed

...

## Tests

...

## Open questions

...
```

После завершения задачи удалить либо очистить.

---

# 20. Рабочий протокол каждой задачи

## 20.1. Перед запуском агента

```powershell
git status --short
graphify check-update .
```

При устаревшем графе:

```powershell
graphify update .
```

Если менялись CMake, зависимости или списки файлов:

```powershell
.\scripts\refresh-code-intel.ps1 `
    -Clean
```

Иначе полный refresh не нужен.

## 20.2. Запуск

```powershell
codex --profile repo
```

## 20.3. Prompt для обычной задачи

```text
Нужно: <конкретная задача>.

Используй каскадное извлечение контекста:

1. Прочитай `mem:core` и только относящиеся к задаче memories.
2. Выполни один или несколько scoped Graphify queries, чтобы определить
   затронутые подсистемы и вероятные входные точки.
3. Через Serena найди точные symbols, definitions, references и callers.
4. Не используй широкий rg и не читай файлы целиком, пока более узкие
   инструменты способны дать ответ.
5. Перед изменением перечисли минимальный набор затронутых символов.
6. Внеси минимальное изменение.
7. Запусти сначала узкие тесты, затем необходимую более широкую проверку.
8. Проверь git diff.
9. Обнови memory только если изменилось устойчивое знание об архитектуре,
   инвариантах, соглашениях или сборке.
```

## 20.4. Когда допустим `rg`

`rg` нужен для:

- строковых литералов;
- preprocessor macros;
- CMake variables;
- TOML/JSON/YAML;
- лог-сообщений;
- generated code;
- комментариев;
- случаев, не покрываемых clangd.

Примеры корректного использования:

```powershell
rg `
    "TIMETABLE_ENABLE_RUNTIME_OVERRIDES" `
    CMakeLists.txt cmake src include tests
```

```powershell
rg `
    "fatal|warning|deprecated" `
    src tests
```

Некорректный шаблон работы:

```text
rg по всему репозиторию
→ открыть 15 файлов
→ перечитать соседние файлы
→ только потом искать символ
```

---

# 21. Проверка изменений

После редактирования агент должен выполнить:

```powershell
git diff --stat
git diff --check
git diff
```

Сборка минимального target:

```powershell
cmake `
    --build build/code-intel `
    --target timetable-transit-assigment `
    --parallel
```

Все тесты:

```powershell
ctest `
    --test-dir build/code-intel `
    --output-on-failure
```

Список тестов:

```powershell
ctest `
    --test-dir build/code-intel `
    --show-only
```

Запуск выбранного теста:

```powershell
ctest `
    --test-dir build/code-intel `
    -R "<regex>" `
    --output-on-failure
```

---

# 22. Обновление индексов после задачи

## 22.1. Graphify

После законченного логического изменения:

```powershell
graphify update .
```

После массовых удалений/переездов:

```powershell
graphify update . --force
```

## 22.2. compilation database

Обновлять, если изменились:

- `CMakeLists.txt`;
- `cmake/*.cmake`;
- `vcpkg.json`;
- triplet;
- target sources;
- include directories;
- definitions;
- C++ standard;
- build options.

```powershell
.\scripts\refresh-code-intel.ps1 `
    -Clean
```

## 22.3. Serena

После обновления compilation database:

```powershell
serena project index
```

Для обычного изменения `.cpp` повторный полный index не нужен.

## 22.4. Memories

Обновлять только если изменились устойчивые факты:

```text
архитектурная граница;
публичный API;
доменный инвариант;
стандартная команда сборки;
структура тестов;
обязательное соглашение.
```

Не записывать:

- временный stack trace;
- одноразовую ошибку;
- содержимое текущего diff;
- большие фрагменты реализации;
- предположение без проверки.

---

# 23. Режим ревью крупного diff

Запуск:

```powershell
codex --profile review
```

Prompt:

```text
Проведи ревью текущего git diff.

1. Используй code-review-graph для первичной оценки изменённых symbols,
   blast radius и потенциально затронутых тестов.
2. Проверяй критичные C++-связи через Serena/clangd.
3. Не читай весь репозиторий и не строй общий архитектурный отчёт.
4. Для каждого замечания укажи конкретный файл/символ, сценарий отказа
   и проверяемое основание.
5. Отдели correctness issues от style и speculative concerns.
```

После ревью вернитесь к основному профилю:

```powershell
codex --profile repo
```

---

# 24. Диагностика типовых ошибок

## 24.1. `No CMAKE_CXX_COMPILER could be found`

Причина: CMake запущен не из Developer PowerShell либо окружение Visual Studio не импортировано.

Проверка:

```powershell
Get-Command cl
Get-Command link
$env:VSCMD_VER
```

Исправление:

1. открыть Visual Studio Developer PowerShell;
2. удалить `build/code-intel`;
3. повторить configure.

---

## 24.2. `Could not find tl-expectedConfig.cmake`

`tl-expected` уже объявлен в `vcpkg.json`. Причина — неактивный vcpkg toolchain или старый CMake cache.

Проверка:

```powershell
$env:VCPKG_ROOT

Test-Path `
    "$env:VCPKG_ROOT\scripts\buildsystems\vcpkg.cmake"
```

Исправление:

```powershell
Remove-Item `
    .\build\code-intel `
    -Recurse `
    -Force `
    -ErrorAction Ignore

cmake --preset code-intel
```

Не задавать вручную `tl-expected_DIR`, если проект использует общий vcpkg manifest.

---

## 24.3. GTest не найден

Проверьте:

```powershell
Get-Content .\vcpkg.json
```

`gtest` уже должен быть в dependencies.

Если он есть, проблема опять относится к vcpkg toolchain или старому cache.

---

## 24.4. Передан `BUILD_TESTING`, но тесты ведут себя иначе

В этом репозитории используется:

```powershell
-DTIMETABLE_BUILD_TESTS=ON
```

или:

```powershell
-DTIMETABLE_BUILD_TESTS=OFF
```

---

## 24.5. `compile_commands.json` отсутствует

Проверить:

```powershell
Get-Content `
    .\build\code-intel\CMakeCache.txt `
    -ErrorAction Ignore |
    Select-String `
    "CMAKE_GENERATOR|CMAKE_EXPORT_COMPILE_COMMANDS"
```

Нужно:

```text
CMAKE_GENERATOR=Ninja
CMAKE_EXPORT_COMPILE_COMMANDS=ON
```

Также конфигурация CMake должна завершиться успешно.

---

## 24.6. Serena не видит cross-file references

Проверить:

```powershell
Test-Path .\compile_commands.json
serena project health-check
```

Затем:

```powershell
serena project index
```

Перезапустить Codex:

```powershell
codex --profile repo
```

---

## 24.7. Codex не загружает конфигурацию

Проверить:

```powershell
codex mcp list
```

Частая причина — неполная секция MCP:

```toml
[mcp_servers.graphify]
enabled = false
```

Такую секцию удалить. Graphify не нужен как пустой MCP.

---

## 24.8. Graphify skill устарел относительно CLI

```powershell
uv tool upgrade graphifyy
graphify codex install --project
```

Проверить изменения в `AGENTS.md`, `.codex` и `.agents`.

---

## 24.9. vcpkg сообщает о baseline/registry

Не обновляйте baseline автоматически. Сначала обновите git metadata локального vcpkg:

```powershell
git `
    -C $env:VCPKG_ROOT `
    fetch `
    --all `
    --tags
```

Повторите configure. `vcpkg x-update-baseline` использовать только при осознанном обновлении версий и коммите соответствующего изменения manifest.

---

# 25. Полная последовательность первого запуска для этого репозитория

```powershell
# 1. Открыть Visual Studio 2026 Developer PowerShell.

cd D:\Development\projects\timetable-transit-assigment

# 2. Проверить toolchain.

$env:VSCMD_VER
Get-Command cl
Get-Command link
Get-Command ninja
Get-Command cmake
Get-Command vcpkg

# 3. Проверить vcpkg.

$env:VCPKG_ROOT

Test-Path `
    "$env:VCPKG_ROOT\scripts\buildsystems\vcpkg.cmake"

# 4. Очистить предыдущую неправильную конфигурацию.

Remove-Item `
    .\build\code-intel `
    -Recurse `
    -Force `
    -ErrorAction Ignore

# 5. Настроить проект.

cmake `
    -S . `
    -B build/code-intel `
    -G Ninja `
    -DCMAKE_BUILD_TYPE=Debug `
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON `
    -DTIMETABLE_BUILD_TESTS=ON `
    -DCMAKE_TOOLCHAIN_FILE="$env:VCPKG_ROOT/scripts/buildsystems/vcpkg.cmake" `
    -DVCPKG_TARGET_TRIPLET=x64-windows

# 6. Собрать.

cmake `
    --build build/code-intel `
    --parallel

# 7. Запустить тесты.

ctest `
    --test-dir build/code-intel `
    --output-on-failure

# 8. Скопировать compilation database.

Copy-Item `
    .\build\code-intel\compile_commands.json `
    .\compile_commands.json `
    -Force

# 9. Создать/обновить Serena project.

if (Test-Path .\.serena\project.yml) {
    serena project index
}
else {
    serena project create --index
}

serena project health-check

# 10. Создать Graphify-граф.

graphify extract . --code-only

# 11. Установить project-scoped интеграцию Graphify с Codex.

graphify codex install --project

# 12. Проверить Git-изменения конфигурации.

git status --short

# 13. Запустить основной профиль Codex.

codex --profile repo
```

После запуска Codex выполните onboarding prompt из раздела 18.

---

# 26. Ежедневная короткая последовательность

```powershell
cd D:\Development\projects\timetable-transit-assigment

git status --short
graphify check-update .

codex --profile repo
```

После задачи:

```powershell
git diff --check
cmake --build --preset code-intel --parallel
ctest --preset code-intel
graphify update .
```

Если CMake и зависимости не менялись, не нужно:

- удалять build tree;
- пересоздавать vcpkg environment;
- повторять полный Serena index;
- перестраивать Graphify с нуля;
- просить агента заново изучать проект.

---

# 27. Практическая формула экономии токенов

```text
Долговременная информация:
    Serena memories

Широкий вопрос:
    Graphify query

Точная C++-связь:
    Serena / clangd

Текущая область изменений:
    git diff

Текстовая деталь:
    rg

Реализация:
    body конкретного symbol
```

Итоговый принцип:

\[
\boxed{
\text{memory}
\rightarrow
\text{graph}
\rightarrow
\text{symbol}
\rightarrow
\text{body}
\rightarrow
\text{diff}
}
\]

Агент не должен «помнить весь репозиторий» в контексте. Он должен иметь дешёвые внешние индексы и каждый раз извлекать минимально достаточное доказательство.

---

# 28. Официальные источники

- CMake: `CMAKE_EXPORT_COMPILE_COMMANDS`  
  https://cmake.org/cmake/help/latest/variable/CMAKE_EXPORT_COMPILE_COMMANDS.html

- CMake Presets  
  https://cmake.org/cmake/help/latest/manual/cmake-presets.7.html

- Microsoft vcpkg — CMake integration  
  https://learn.microsoft.com/en-us/vcpkg/users/buildsystems/cmake-integration

- Microsoft vcpkg — manifest mode  
  https://learn.microsoft.com/en-us/vcpkg/consume/manifest-mode

- Serena — C/C++ setup  
  https://oraios.github.io/serena/03-special-guides/cpp_setup.html

- Serena — project workflow  
  https://oraios.github.io/serena/02-usage/040_workflow.html

- Serena — memories and onboarding  
  https://oraios.github.io/serena/02-usage/045_memories.html

- Codex — advanced configuration and profiles  
  https://developers.openai.com/codex/config-advanced

- Codex — configuration reference  
  https://developers.openai.com/codex/config-reference

- Graphify repository and CLI reference  
  https://github.com/Graphify-Labs/graphify
