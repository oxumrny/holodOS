# Выпуск в TestFlight

Оба приложения в одном проекте: `ios/HolodOS/HolodOS.xcodeproj`. Team и автоматическая подпись уже настроены.

| Приложение | Схема | Bundle ID |
|------------|-------|-----------|
| holodOS | `HolodOS` | `com.xenbi.holodos.app` |
| Suddenly Hungry | `SuddenlyHungry` | `com.xenbi.suddenlyhungry.app` |

## Шаги

1. **Открыть проект.**
   ```bash
   open ~/holodOS/ios/HolodOS/HolodOS.xcodeproj
   ```
2. **Выбрать схему.** Вверху окна Xcode, по центру — надпись вида «HolodOS › iPhone 17 Pro». Нажать на **левую** часть (название с иконкой) и выбрать нужную схему.
3. **Выбрать устройство.** Нажать на **правую** часть той же надписи и выбрать **Any iOS Device (arm64)**. С симулятором пункт Archive будет серым.
4. **Подпись (один раз на приложение).** Слева синий значок **HolodOS** → в **Targets** нужное приложение → вкладка **Signing & Capabilities**: галочка **Automatically manage signing**, **Team** — та же, что у holodOS. Если Xcode пишет про профиль — **Try Again**.
5. **Приложение в App Store Connect (один раз).** appstoreconnect.apple.com → Apps → «+» → New App: iOS, имя, язык Russian, нужный Bundle ID, SKU — любое слово.
6. **Собрать.** Меню **Product → Archive**. Откроется **Organizer** → **Distribute App** → **TestFlight & App Store** → **Distribute**.
7. Через 10–30 минут сборка появится в App Store Connect на вкладке **TestFlight**. Добавить второго человека в тестировщики.

## Номер сборки

Каждая загрузка требует нового номера. Если Xcode говорит, что такой уже есть: target → вкладка **General** → **Build**, увеличить на единицу.

## Что выпускать

- После изменений только в Suddenly Hungry — его сборку.
- После изменений в `HolodOS/` или в общих файлах (`Product.swift`, `SupabaseClient.swift`, `CategoryDetector.swift`) — обе.
- Сначала применить миграции, потом выпускать сборки, которым они нужны.
