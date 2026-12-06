# Система сбора диагностических логов в Dopamine (для разработки JB на iOS 27.3 / A18)

## Что сделано

Добавлен `DOJBDebugLog` — сборщик структурированных логов при каждой попытке джейлбрейка.

### Файлы
- `Dopamine-roothide/Application/Dopamine/Jailbreak/DOJBDebugLog.h` — API
- `Dopamine-roothide/Application/Dopamine/UI/DOUIManager.m` — реализация (148 строк, добавлена сюда, чтобы не править `.pbxproj`; новый `.m` не нужно регистрировать)
- `Dopamine-roothide/Application/Dopamine/Jailbreak/DOJailbreaker.m` — 26 точек логирования

### Куда пишется
`<Documents>/dopamine_debug.log` приложения Dopamine. Достать можно через:
- Files app (папка Dopamine → Documents),
- `idevicebackup2` / `idevicepair`,
- любой file-менеджер с доступом к контейнеру приложения.

Формат: построчно, с таймстампом `yyyy-MM-dd HH:mm:ss.SSS`, каждая попытка обрамлена
`========== DOPAMINE DEBUG SESSION START/END ==========`.

## Что логируется

1. **Окружение** (`logEnvironment`)
   - `model`, `cpuFamily` (hex), `build` (`kern.osversion`), `os`
   - `kernel.release`, `kernel.version`, извлечённый `xnu=...`
   - `isArm64e`, `isSPTM`, `isPACBypassRequired`, `isJailbroken`

2. **Выбор эксплойтов** (`logExploitSelection`)
   - выбранные `KERNEL / PAC / PPL` (identifier, priority, type)
   - полный список всех эксплойтов с `supported=1/0`

3. **XPF patchfinding**
   - пути `kernelPath`, `sptmPath`, `txmPath`
   - `xpf_start result=<int> error=<char*>`
   - `xpf offset dict=OK|NULL error=<char*>`

4. **doExploitation**
   - `selected kernel/pac/ppl`
   - `isPACBypassRequired / isPPLBypassRequired / isSPTM`
   - для каждого: `load=<rc>`, `run=<rc>`, `elapsed=<sec>`

5. **Ошибки** — `logError:atStage:`: `stage`, `code`, `domain`, `description`
6. **Финализация** — длительность сессии

## Как это поможет разработке

На iOS 27.3/A18 лог покажет точно:
- что XPF не знает xnu-11417 (`xpf offset dict=NULL`) — первая фатальная точка;
- если бы XPF прошёл — какой именно exploit выбран и с каким кодом он упал;
- реальные `cpuFamily`/`build`/`xnu` для добавления новых патчей без догадок.

Это **диагностика**, а не байпас: логгер не меняет поведение эксплойтов, только записывает факты.

## Статус патчей в дереве
- `DPSupportedRanges.End → 27.3`, A18 в PPL-списках (тест)
- `Titan: SOC_A18` + `case CPUFAMILY_ARM_TAHITI` (тест, оффсеты с A17)
- `DOExploit.m: case CPUFAMILY_ARM_TAHITI → thisCPU=@"A18"` (реальный багфикс)
- система логирования (этот документ)

Сборка: как обычный Dopamine (`BUILD.md` / GitHub Actions). Новые `.m`-файлы не добавлены — реализация в уже компилируемом `DOUIManager.m`.
