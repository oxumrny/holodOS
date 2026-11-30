# «Отложить» продукт — инструкция для iOS (Swift)

**Статус: сделано в `ios/HolodOS`.** Этот файл остаётся исходным ТЗ.

Отличие кода от текста ниже: секция «Отложено» показывается и в холодосе, и в покупках (`allowsPause` включён на обоих экранах), а не только на вкладке покупок. Веб `is_paused` не фильтрует. Общий контракт — [BEHAVIOR.md](./BEHAVIOR.md).

ТЗ для **нативного** holodOS iOS.  
Стек: **Swift, SwiftUI, supabase-swift** — см. [IOS_2.0.md](./IOS_2.0.md).

**Не Capacitor, не WebView, не правки React-кода** (кроме общей миграции Supabase по запросу).

---

## Цель

Пользователь может **убрать продукт из активных списков**, не удаляя его из приложения:

- не в **холодосе** (main, `status = active`);
- не в **списке покупок** (main, `status = finished`).

Продукт остаётся в БД и в секции **«Отложено»** на вкладке «Покупки».

**Типичные случаи:** сезонные продукты, «хочу редко», шум перед походом в магазин.

---

## Принципы

- **Не новый `status`** — остаются `active` | `finished`; флаг **`is_paused`**.
- **Отложить ≠ удалить** — row в `products` сохраняется.
- **Возобновить** — `is_paused = false`, продукт снова на вкладке по `status`.
- **По умолчанию** — `is_paused = false`.
- v1 **без** даты «напомнить с …».
- UI — **системный iOS** (List, swipeActions, SF Symbols), без emoji.

---

## Ветвление и scope

| | |
|--|--|
| Ветка | `cursor/ios-2.0` |
| Код | только `ios/HolodOS/…` |
| Веб `src/` | **не менять** в этой итерации |
| Supabase | одна миграция `is_paused` (общая с вебом; `DEFAULT false`) |
| Рецепты / Settings на iOS | **out of scope**; правила рецептов — когда появится экран рецептов |

---

## Модель данных

### Миграция (Supabase)

**Файл:** `supabase/migrate-product-paused.sql`

```sql
alter table products
  add column if not exists is_paused boolean not null default false;

create index if not exists products_is_paused_idx
  on products (is_paused)
  where is_paused = true;
```

Применить к общему проекту Supabase (веб продолжит работать: колонка с default).

### Swift — `Product.swift`

```swift
struct Product: … {
    // existing fields
    let isPaused: Bool

    enum CodingKeys: String, CodingKey {
        // …
        case isPaused = "is_paused"
    }
}
```

В `init(from decoder:)` — `decodeIfPresent(Bool.self, forKey: .isPaused) ?? false`.

### Логика видимости

| status | is_paused | Холодос (main) | Покупки (main) | Отложено |
|--------|-----------|----------------|----------------|----------|
| active | false | ✅ | — | — |
| active | true | ❌ | — | ✅ |
| finished | false | — | ✅ | — |
| finished | true | — | ❌ | ✅ |

**v1:** секция «Отложено» **только на вкладке «Покупки»**, показывает **все** paused (и `active`, и `finished`).

---

## Этап 1 — `ProductService.swift`

**Fetch:** поле `is_paused` приходит в `.select()` автоматически.

**Фильтрация visible** — на клиенте после fetch (проще parity с текущим API):

```swift
extension Product {
    var isVisibleInMainList: Bool { !isPaused }
}

extension Array where Element == Product {
    func visibleInMainList() -> [Product] { filter(\.isVisibleInMainList) }
    func pausedOnly() -> [Product] { filter(\.isPaused) }
}
```

**Новые методы:**

```swift
func pauseProduct(id: UUID) async throws
  // update is_paused = true

func resumeProduct(id: UUID) async throws
  // update is_paused = false
```

**Payload:**

```swift
private struct PausePayload: Encodable {
    let isPaused: Bool
    enum CodingKeys: String, CodingKey { case isPaused = "is_paused" }
}
```

**Обновить существующие переходы** — сбрасывать pause:

| Метод | Дополнительно в update |
|-------|------------------------|
| `markAsFinished` | `is_paused: false` |
| `restoreProduct` | `is_paused: false` |
| `addProduct` (insert) | `is_paused: false` (default в БД достаточно) |

**Не менять при pause/resume:** `status`, `finished_at`, `category`, `is_favorite`.

---

## Этап 2 — `ProductsStore.swift`

**Состояние:**

```swift
private(set) var pausedProducts: [Product] = []
```

**После каждого fetch / refresh:**

- `fridgeProducts` = raw active → `visibleInMainList()`
- `shoppingProducts` = raw finished → `visibleInMainList()`
- `pausedProducts` = union всех paused (отдельный fetch **или** второй проход — см. ниже)

**Рекомендуемый fetch paused:**

```swift
func fetchPausedProducts() async throws -> [Product] {
    try await client.from("products")
        .select()
        .eq("is_paused", value: true)
        .order("name")
        .execute()
        .value
}
```

**Публичные методы:**

```swift
func pauseProduct(_ product: Product) async throws
func resumeProduct(_ product: Product) async throws
```

После успеха — `refreshAll()` + `loadPaused()` (или один метод `refreshAllIncludingPaused`).

**Haptic** (как при переносе): `UINotificationFeedbackGenerator().notificationOccurred(.success)` на pause/resume — опционально `.impactOccurred(.light)`.

---

## Этап 3 — UI: список покупок (приоритет)

**Файлы:** `ShoppingListView.swift`, `ProductListView.swift` (или отдельный `PausedProductsSection.swift`)

### Main list

- `ProductListView` для `.finished` рендерит только **non-paused** (уже отфильтровано в store).
- Поиск — только по visible main list.

### Swipe «Отложить»

На строке **finished** в main list — **leading** swipe (чтобы не конфликтовать с trailing «Куплено»):

```swift
.swipeActions(edge: .leading) {
    Button("Отложить") {
        Task { await store.pauseProduct(product) }
    }
    .tint(.orange) // или .secondary
}
```

Trailing «Куплено» — без изменений.

### Секция «Отложено»

- В **`ShoppingListView`** — обернуть или расширить list: под основными секциями.
- **Скрыта**, если `pausedProducts.isEmpty`.
- **DisclosureGroup** (свёрнута по умолчанию):

```
▸ Отложено (3)
  [развернуть]
    курица (холодос)     [Вернуть]
    клубника (покупки)   [Вернуть]
```

- Иконки статуса — **SF Symbols**, не emoji:
  - `active` + paused → `refrigerator`
  - `finished` + paused → `cart`
- Строка: swipe **«Вернуть»** (trailing, green) или кнопка в row.
- **Без** «Куплено» / «Закончилось» в секции отложенных.

### Empty

- Main empty — как сейчас; paused не влияет на «Список покупок пуст».

---

## Этап 4 — UI: холодос

**Файл:** `FridgeListView.swift` / `ProductListView` для `.active`

- Main: только `active && !isPaused` (через store).
- Секции «Отложено» на холодосе **нет** в v1.
- Swipe «Отложить» на active row — **не в v1** (основной кейс — shopping clutter); pause только с покупок или позже из Settings.

---

## Этап 5 — Настройки продукта (iOS)

**Out of scope**, пока нет экрана Settings в iOS ([IOS_2.0.md](./IOS_2.0.md)).

Когда появится — Toggle «Отложено» + footnote: «Не показывается в холодосе и списке покупок».

---

## Этап 6 — Рецепты (когда будут на iOS)

Порт правила из `src/lib/recipeStatus.ts`:

- в `activeProductIds` **не включать** paused;
- paused `finished` — не «в списке покупок», подпись **«отложено»**.

До экрана рецептов — **не блокер** для этой итерации.

---

## Этап 7 — Parity с вебом (справочно)

Веб-агент может реализовать ту же колонку позже в `src/`. iOS-агент **не ждёт** веб UI.

Общее только:

- колонка `is_paused`;
- семантика pause / resume / сброс при mark finished & restore.

---

## Копирайт (RU)

| Элемент | Текст |
|---------|--------|
| Секция | Отложено |
| Swipe / действие | Отложить |
| Вернуть | Вернуть |
| Accessibility | «Отложить продукт», «Вернуть в списки» |

---

## Не делать в v1

- Capacitor, WebView, React
- `snoozed_until`
- Третий `status`
- Отдельная вкладка «Кладовая»
- Pause swipe на холодосе
- Изменения `src/` на вебе

---

## Definition of Done

- [ ] Миграция `is_paused` применена к Supabase
- [ ] `Product` декодирует `is_paused`
- [ ] `ProductService`: `pauseProduct`, `resumeProduct`; mark/restore сбрасывают pause
- [ ] `ProductsStore`: visible lists + `pausedProducts`
- [ ] «Покупки»: main без paused; swipe «Отложить»; секция «Отложено» (DisclosureGroup)
- [ ] «Холодос»: main без paused
- [ ] Haptic на pause/resume (как при переносе)
- [ ] Pull-to-refresh обновляет и paused
- [ ] Сборка Xcode без ошибок; ветка `cursor/ios-2.0`

### Сквозной сценарий

1. Клубника `finished`, не paused → в «Покупки».
2. Swipe «Отложить» → исчезла из main, в «Отложено (1)».
3. «Вернуть» → снова в «Покупки».
4. Swipe «Куплено» → `active`, не paused → в «Холодос».
5. Продукт с `is_paused = true` в БД (с веба) → на iOS не в main, виден в «Отложено».

---

## Порядок работ

1. `supabase/migrate-product-paused.sql`
2. `Product.swift` — поле + decode
3. `ProductService.swift` — pause/resume + сброс в mark/restore
4. `ProductsStore.swift` — фильтры + paused fetch
5. `ProductListView` — leading swipe «Отложить» (только `.finished`)
6. `ShoppingListView` + секция «Отложено»
7. Тест на симуляторе

**Стартовый промпт для агента:**

> В ветке `cursor/ios-2.0` реализуй «Отложить продукт» в **нативном SwiftUI** по PAUSED_PRODUCTS_IMPLEMENTATION.md. Не трогай `src/`. Capacitor не использовать.

---

## Ключевые файлы (iOS)

| Файл | Изменения |
|------|-----------|
| `ios/HolodOS/HolodOS/Data/Product.swift` | `isPaused` |
| `ios/HolodOS/HolodOS/Data/ProductService.swift` | pause/resume, payloads |
| `ios/HolodOS/HolodOS/Features/SharedProducts/ProductsStore.swift` | store, refresh |
| `ios/HolodOS/HolodOS/Features/SharedProducts/ProductListView.swift` | swipe «Отложить» |
| `ios/HolodOS/HolodOS/Features/Shopping/ShoppingListView.swift` | секция «Отложено» |
| `supabase/migrate-product-paused.sql` | новый |
