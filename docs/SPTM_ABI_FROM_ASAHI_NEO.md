# SPTM ABI — публичные findings из asahi_neo (НЕ эксплойт, НЕ патч)

Источник: https://github.com/rusch95/asahi_neo (клон в ~/ipsw_work/asahi_neo,
коммит 8f992cc, 2026-03-20). Это **документация по интерфейсу**, а не рабочий байпас.

## Что реально есть в asahi_neo
- `docs/SPTM_FINDINGS.md` — reverse-engineered ABI SPTM из публичной статьи
  Steffin & Classen (arXiv:2510.09272) и m1n1.
- `xnu_shim/README.md` — явно: **"Not yet implemented"**. Папка пуста, нет ни одного
  `.c`/`.patch`. Hook в `IOPlatformExpert::start()` только запланирован.
- `scripts/*.py` — утилиты: extract_im4p, diff_sptm_blobs, extract_sptm_calls,
  probe_sptm (требует m1n1 на железе), wrap_im4p. Ни один не генерирует эксплойт.
- `scripts/reinstall_m1n1.sh` — установка m1n1 в Linux-том на **Mac** через
  `csrutil disable && bputil -nkcas && kmutil` (Permissive Security). Пути зашиты
  на `/Users/rusch/Projects/...`.

## Подтверждённый ABI (из docs/SPTM_FINDINGS.md)
- `genter = 0x00201420`, `gexit = 0x00201400` — кастомные кодировки Apple, НЕ HINT NOP
  (старая гипотеза `0xD503409F`/`0xD503411F` помечена INVALIDATED).
- Регистры: `SPRR_CONFIG=S3_6_C15_C1_0`, `GXF_CONFIG=S3_6_C15_C1_2`,
  `GXF_ENTER=S3_6_C15_C8_1`, `SPRR_PERM_EL1=S3_6_C15_C1_6`.
- Вызов SPTM: `x16 = (domain<<48) | (table_id<<32) | endpoint_id`; x0–x7 — аргументы.
  домены: 1=XNU, 2=TXM, 3=SK; таблицы: 0=XNU_BOOTSTRAP; endpoints: 1=RETYPE,
  2=MAP_PAGE, 3=MAP_TABLE, 13=SWITCH_ROOT, 14=REGISTER_CPU.
- SPTM capability-based: нет per-call проверки идентичности XNU. BUT это описание
  легитимного ABI, а не обход: чтобы его вызвать, нужно уже исполняться в
  доверенном домене XNU_BOOTSTRAP, что требует подписанного kernelcache.

## Почему НЕЛЬЗЯ перенести в Dopamine для iPhone 16e / iOS 27.3
1. asahi_neo работает на **A18 Pro (t8140, MacBook Neo, Mac17,5)**, а не на A18 (T8140a/Tupai).
2.Tamabh использует **Permissive Security** — пользовательский режим Mac (`bputil -nkcas`).
   На iPhone такого режима нет: iBoot всегда требует Apple-подпись.
3. macOS на t8140 грузит **PPL**, SPTM активируется iBoot только для iOS-стиля kernelcache.
4. В asahi_neo **нет эксплойта**: shim не написан, проект застрял на 26-й итерации
   выхода PMU из standby, USB не работает.
5. Titan в Dopamine — это PPL/SPTM bypass через IOGPU на A14–A17 / iOS 16.1–17.3.1;
  Chunk ABI из asahi_neo неPatched для 17.4+, и новых уязвимостей не даёт.

Вывод: перенести нечего. Файл служит только справкой по ABI для будущих исследований.
