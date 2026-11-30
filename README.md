# holodOS

Семейный проект: два iOS-приложения на одной базе Supabase.

| Приложение | Что делает |
|------------|------------|
| **holodOS** | что есть дома (холодос) и что купить (покупки), с метками «для рациона» |
| **Suddenly Hungry** | рецепты, план блюд на ближайшие дни, подбор под силы и вечер, утренняя карточка |
| Веб (`src/`) | заморожен; старое описание — [docs/pages/web.md](docs/pages/web.md) |

## Документация

- **[docs/README.md](docs/README.md)** — карта: страницы, фичи, данные, процесс.
- **[CLAUDE.md](CLAUDE.md)** — как работать в репозитории (читается в каждом новом чате).

## Быстрый старт iOS

```bash
cd ios/HolodOS
cp Configs/Secrets.example.xcconfig Configs/Secrets.xcconfig   # вписать URL и anon key Supabase
open HolodOS.xcodeproj
```

Схемы `HolodOS` и `SuddenlyHungry`. Подробности — [ios/HolodOS/README.md](ios/HolodOS/README.md), выпуск — [docs/process/release.md](docs/process/release.md).

Репозиторий: [github.com/oxumrny/holodOS](https://github.com/oxumrny/holodOS).
