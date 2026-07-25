# Terminal Development Guide

A practical cheat sheet for terminal-based development with PowerShell on Windows. The focus is moving around projects quickly, working with files, searching code, editing, running builds and tests, and using CLI tools effectively.

## Basic Principles

Most commands have built-in help:

```powershell
command --help
Get-Help Get-ChildItem -Examples
Get-Command rg
Get-Alias ls
```

Check which program will be executed:

```powershell
Get-Command git
where.exe git
```

Quote paths that contain spaces:

```powershell
cd "D:\Development\my project"
```

For paths with PowerShell wildcard characters (`[`, `]`, `*`, `?`), use `-LiteralPath`:

```powershell
Remove-Item -LiteralPath ".\build[old]" -Recurse
```

## File System Navigation

Show the current directory:

```powershell
pwd
Get-Location
```

Change directories:

```powershell
cd D:\Development\projects
cd ..
cd ..\other-project
```

Return to the previous location:

```powershell
Push-Location .\src
Pop-Location
```

List directory contents:

```powershell
ls
ls -Force
Get-ChildItem
Get-ChildItem -Recurse -Depth 2
```

If `eza` is available, it is more convenient than the built-in `ls`:

```powershell
eza
eza -la
eza -T -L 2
eza --git -la
```

Jump quickly to frequently used directories with `zoxide`, if the integration is enabled:

```powershell
z src
zi
zoxide query project-name
```

## Creating, Copying, Moving, And Deleting

Create a directory:

```powershell
mkdir src
New-Item -ItemType Directory -Path .\src
```

Create a file:

```powershell
New-Item -ItemType File -Path .\README.md
```

Create a directory and move into it:

```powershell
mkdir build
cd build
```

Copy files or directories:

```powershell
Copy-Item .\README.md .\README.backup.md
Copy-Item .\src .\src-copy -Recurse
```

Move or rename:

```powershell
Move-Item .\old-name.cpp .\new-name.cpp
Rename-Item .\old-name.cpp new-name.cpp
```

Delete a file:

```powershell
Remove-Item .\temp.txt
```

Delete a directory recursively:

```powershell
Remove-Item .\build -Recurse
```

Use `Remove-Item -Recurse -Force` carefully. Before deleting, it is often useful to inspect what the command would affect:

```powershell
Get-ChildItem .\build -Recurse
```

## Reading Files

Print a file:

```powershell
Get-Content .\README.md
```

Show the first or last lines:

```powershell
Get-Content .\app.log -Head 50
Get-Content .\app.log -Tail 100
```

Follow a log:

```powershell
Get-Content .\app.log -Tail 100 -Wait
```

If `bat` is available, it is convenient for reading code:

```powershell
bat .\src\main.cpp
bat -n .\src\main.cpp
bat --paging=never .\README.md
```

## Editing Files

Open a file quickly in `nano`:

```powershell
nano .\README.md
nano .\src\main.cpp
```

If VS Code is installed:

```powershell
code .
code .\src\main.cpp
```

Open an editor from an environment variable:

```powershell
& $env:EDITOR .\README.md
```

Write short text to a file:

```powershell
"hello" | Set-Content .\note.txt
"another line" | Add-Content .\note.txt
```

For code and configuration files, prefer an editor over assembling large files through terminal one-liners.

## Finding Files

Show all project files:

```powershell
rg --files
```

Find a file by name with `fd`:

```powershell
fd main
fd main -e cpp
fd test -t f
fd build -t d
```

Search hidden files as well:

```powershell
fd config -H
rg --files --hidden
```

Exclude directories:

```powershell
fd . -E build -E .git
rg --files -g '!build/**' -g '!.git/**'
```

## Searching Code

`rg` is usually the main tool for searching through a project.

Search for text:

```powershell
rg "class User"
rg "TODO"
```

Show line numbers:

```powershell
rg -n "parseConfig"
```

Ignore case:

```powershell
rg -i "warning"
```

Use smart case: if the query has an uppercase letter, the search is case-sensitive; otherwise, it is case-insensitive:

```powershell
rg -S "httpClient"
```

Search only selected files:

```powershell
rg "main" -g "*.cpp"
rg "main" -g "*.java"
rg "timeout" .\src
```

Search by file type:

```powershell
rg "Exception" -t java
rg "std::vector" -t cpp
rg "describe" -t js
```

Show context around matches:

```powershell
rg "connect" -C 3
rg "connect" -A 5
rg "connect" -B 5
```

Search hidden files, excluding `.git`:

```powershell
rg "token" --hidden -g "!.git/**"
```

Show only matching file names:

```powershell
rg -l "deprecatedFunction"
```

## Fuzzy Search

If `fzf` is available, it works well with `fd` and `rg`.

Select a file interactively:

```powershell
fd . | fzf
```

Select a file and open it in `bat`:

```powershell
$file = fd . | fzf
if ($file) { bat $file }
```

Select a search result:

```powershell
rg -n "TODO" | fzf
```

## Git

Short status:

```powershell
git status -sb
```

Inspect changes:

```powershell
git diff
git diff -- .\src\main.cpp
git diff --stat
```

If `delta` is configured, diffs become easier to read:

```powershell
git diff | delta
```

Stage changes:

```powershell
git add .\src\main.cpp
git add -p
```

Unstage a file without deleting changes:

```powershell
git restore --staged .\src\main.cpp
```

Inspect history:

```powershell
git log --oneline --graph --decorate -20
git show HEAD
git blame .\src\main.cpp
```

Branches:

```powershell
git branch
git switch main
git switch -c feature/name
```

Commit:

```powershell
git commit -m "Describe change"
```

Interactive Git UI:

```powershell
lazygit
```

GitHub CLI:

```powershell
gh auth status
gh repo view
gh pr list
gh pr checkout 123
```

## Builds And Tests

Commands depend on the project. Start by inspecting root-level files:

```powershell
ls
rg --files -g "CMakeLists.txt" -g "pom.xml" -g "build.gradle*" -g "package.json" -g "Cargo.toml" -g "go.mod" -g "justfile" -g "Makefile"
```

CMake/C++:

```powershell
cmake -S . -B build
cmake --build build
ctest --test-dir build --output-on-failure
```

CMake with a configuration:

```powershell
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug
cmake --build build --config Debug
ctest --test-dir build -C Debug --output-on-failure
```

Maven/Java:

```powershell
mvn test
mvn package
```

Gradle/Java:

```powershell
.\gradlew.bat test
.\gradlew.bat build
```

Node.js:

```powershell
npm install
npm test
npm run build
```

If the project has a `justfile`:

```powershell
just --list
just test
just build
```

## Running Programs And Environment

Run an executable from the current directory:

```powershell
.\app.exe
.\build\Debug\app.exe --help
```

Set an environment variable for the current terminal:

```powershell
$env:APP_ENV = "dev"
$env:RUST_LOG = "debug"
```

Remove a variable:

```powershell
Remove-Item Env:APP_ENV
```

Check the exit code of a native program:

```powershell
$LASTEXITCODE
```

Check whether the last PowerShell command succeeded:

```powershell
$?
```

Measure execution time:

```powershell
Measure-Command { cmake --build build }
```

Compare commands with `hyperfine`:

```powershell
hyperfine "rg TODO" "git grep TODO"
```

## JSON, YAML, And Text

JSON with `jq`:

```powershell
jq . .\package.json
jq '.scripts' .\package.json
jq -r '.name' .\package.json
```

JSON with PowerShell:

```powershell
Get-Content .\package.json | ConvertFrom-Json
```

YAML with `yq`:

```powershell
yq . .\config.yml
yq '.services' .\docker-compose.yml
```

Replace text with `sd`:

```powershell
sd "oldName" "newName" .\src\main.cpp
```

Before a bulk replacement, inspect the affected places first:

```powershell
rg "oldName"
```

## Archives

Extract with `7z`:

```powershell
7z x .\archive.zip -o.\out
```

Create an archive:

```powershell
7z a .\source.zip .\src
```

If `ouch` is available, it provides a simpler interface:

```powershell
ouch decompress .\archive.tar.gz
ouch compress .\src .\src.zip
```

## Sizes, Statistics, And Processes

Directory sizes with `dust`:

```powershell
dust
dust .\build
```

Code statistics with `tokei`:

```powershell
tokei
tokei .\src
```

System monitoring with `btm`:

```powershell
btm
```

PowerShell processes:

```powershell
Get-Process
Get-Process | Where-Object ProcessName -like "*java*"
Stop-Process -Name java
```

## Terminal File Managers

If `yazi` is available:

```powershell
yazi
```

If `broot` is available:

```powershell
broot
```

They are useful when you need to inspect a project tree quickly, rename files, or move through directories.

## Useful Recipes

Find large files:

```powershell
Get-ChildItem -Recurse -File |
  Sort-Object Length -Descending |
  Select-Object -First 20 FullName, Length
```

Find recently changed files:

```powershell
Get-ChildItem -Recurse -File |
  Sort-Object LastWriteTime -Descending |
  Select-Object -First 20 FullName, LastWriteTime
```

Find all TODO/FIXME markers:

```powershell
rg -n "TODO|FIXME|HACK"
```

Find files tracked by Git:

```powershell
git ls-files
```

Show ignored files:

```powershell
git status --ignored -s
```

Clean a typical CMake build directory:

```powershell
Remove-Item .\build -Recurse
```

Inspect `PATH`:

```powershell
$env:Path -split ';'
```

## Minimal Daily Loop

```powershell
git status -sb
rg "search term"
cmake --build build
ctest --test-dir build --output-on-failure
git diff
git add -p
git commit -m "Message"
```

For Java projects, the CMake/CTest steps are usually replaced with:

```powershell
.\gradlew.bat test
```

or:

```powershell
mvn test
```

The main idea: understand the project structure first with `ls`, `rg --files`, and `fd`; search code with `rg`; edit in an editor; verify with builds and tests; and commit with Git.
