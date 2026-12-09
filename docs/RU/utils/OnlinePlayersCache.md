# Online Players Cache

Кэш SteamID онлайн-игроков.

Модуль **OnlinePlayersCache** решает проблему мультиплеера Project Zomboid, при которой метод `character:getSteamID()` на стороне сервера возвращает `double` число с потерей точности последних разрядов 64-битного SteamID.

Модуль автоматически собирает точные 64-битные SteamID от подключающихся клиентов, верифицирует их на сервере и предоставляет API для получения `SteamID` по имени персонажа (`username`).

---

## Как это работает

1. **Передача с подтверждением (ACK):** После спавна персонажа клиент начинает отправлять серверу свой 64-битный SteamID (`getCurrentUserSteamID()`) каждые 2 секунды (максимум 10 попыток), пока сервер не пришлёт подтверждение `AckSteamID`. Это гарантирует доставку даже при высоких задержках и прогрузке чанков при входе.
2. **Защита от спуфинга:** Сервер сопоставляет `SteamID` исключительно с `character:getUsername()` из серверного объекта `IsoPlayer`, проверяет формат строки (15–20 цифр) и сверяет числовое представление с `character:getSteamID()`.
3. **Автоматическая очистка (Vacuum):** Раз в 30 секунд сервер сверяет кэш со списком активных игроков (`getOnlinePlayers()`) и удаляет записи тех, кто покинул сервер.

---

## Подключение модуля

Чтобы использовать API в своём серверном скрипте, подключите модуль через `require` (если ваш мод зависит от **Server Tweaker**):

```lua
require "serverutils/OnlinePlayersCache/OnlinePlayersCache"
```

> **Примечание:** Модуль инициализируется автоматически на стороне сервера при загрузке. Никаких дополнительных вызовов `init()` не требуется.

---

## Справочник API (Server-Side)

### `OnlinePlayersCache.GetSteamID(username)`
Возвращает точный 64-битный SteamID игрока в виде строки по его игровому нику.

* **Параметры:**
    * `username` (`string`) — имя пользователя (`character:getUsername()`).
* **Возвращает:**
    * `string | nil` — 17-значная строка SteamID64 (например, `"76561198012345679"`), если игрок онлайн и его ID зарегистрирован, либо `nil`.

---

### `OnlinePlayersCache.GetPlayers()`
Возвращает поверхностную копию текущего словаря всех онлайн-игроков в кэше.

* **Возвращает:**
    * `table<string, string>` — таблица формата `{ ["Username"] = "76561198012345679", ... }`. Изменение возвращённой таблицы не затрагивает внутренний кэш модуля.

---

### `OnlinePlayersCache.AddPlayer(character, steamID)`
Вручную регистрирует или обновляет запись для указанного объекта `IsoPlayer` после прохождения всех проверок валидности.

* **Параметры:**
    * `character` (`IsoPlayer`) — серверный объект игрока.
    * `steamID` (`string`) — 64-битный SteamID в виде строки.
* **Возвращает:**
    * `boolean` — `true`, если данные прошли валидацию и записаны в кэш, иначе `false`.

---

### `OnlinePlayersCache.DelPlayer(username)`
Принудительно удаляет запись игрока из кэша по его нику.

* **Параметры:**
    * `username` (`string`) — имя пользователя для удаления.

---

## Пример использования

```lua
local function logPlayerAction(character, actionName)
    if not player then return end

    local username = character:getUsername()
    local steamID = OnlinePlayersCache.GetSteamID(username) or "unknown"

    print(string.format("[MyMod] Player '%s' [%s] performed: %s", username, steamID, actionName))
end
```
