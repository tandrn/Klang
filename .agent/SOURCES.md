# Основания рабочего процесса

Проверено 2026-12-31. Использованы первичные руководства OpenAI и Anthropic, а не
пересказы курсов. Это источники принципов; они не задают универсальную норму 100 ходов.

| Источник | Что применили |
| --- | --- |
| OpenAI, [Best practices](https://learn.chatgpt.com/guides/best-practices.md) | Краткий AGENTS.md, контекст под задачу, явный результат и необходимая проверка |
| OpenAI, [Using PLANS.md for multi-hour problem solving](https://developers.openai.com/cookbook/articles/codex_exec_plans) | Возобновляемая запись прогресса/решений/проверок; для Klang облегчена до STATE + task record |
| OpenAI, [Codex prompting guide](https://developers.openai.com/cookbook/examples/codex/prompting/readme) | Группировка независимых чтений, целевой поиск, продолжение по результатам, проверка реализации |
| Anthropic, [Effective context engineering for AI agents](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents) | Контекст по необходимости, compaction и структурированные внешние заметки, ограниченные задачи подагентов |
| Anthropic, [Effective harnesses for long-running agents](https://www.anthropic.com/research/effective-harnesses-for-long-running-agents) | Файл текущего прогресса, небольшие законченные этапы, сохранение проверяемого состояния между сессиями |
| Anthropic, [Building effective agents](https://www.anthropic.com/research/building-effective-agents) | Начинать с простого процесса; усложнять оркестрацию при конкретной выгоде |

Локальные документы проекта изучены прежде создания памяти: AGENTS.md, README.md,
MOTION.md, IMPORT-ROADMAP.md, klang-development, роли .codex/agents, существующий
workspace handoff и CODE-MAP. Подробности функций сохранены там, не переписаны в память.
Текущие rotation-сводки дополнительно сверены с xcresulttool; код приложения не менялся.

Выбор .agent/, размеры записей, пороги 60/75/85, один редактор памяти и конкретные
контрольные точки — решения Klang под пользовательское ограничение. Это не доказанная
оптимальная схема, не счётчик/ограничитель API и не обещание заданной экономии.
Оценивать на реальных задачах: повторные расследования, потерянные требования, регрессии,
необходимость повторных чтений и реально доступный расход. Не тратить отдельные ходы
только на сбор метрик, если среда их не предоставляет.
