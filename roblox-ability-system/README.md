# Серверная система способностей для Roblox (Luau)

Небольшая, но не игрушечная основа: **рывок на Q** и **огненный шар на E**. Практически каждая исполняемая строка снабжена русским комментарием прямо над ней — код можно читать сверху вниз как объяснение.

## Почему система устроена именно так

```text
Клавиатура игрока
      ↓
AbilityController.client.lua  — сообщает только намерение
      ↓ RemoteEvent
AbilityService.lua            — проверяет имя, типы, персонажа,
      │                          cooldown, энергию и дальность
      ↓
Dash.lua / Fireball.lua       — выполняет разрешённое действие на сервере
```

Главный принцип: **клиенту нельзя доверять**. Клиент не передаёт урон, стоимость, cooldown, скорость или цель-гуманоид. Он отправляет лишь имя способности и, при необходимости, точку мыши. Сервер самостоятельно принимает решение и наносит урон.

## Структура

- `src/ReplicatedStorage/AbilitySystem/AbilityDefinitions.lua` — общие названия, клавиши и настройки. Клиент читает клавиши, но сервер всё равно использует собственную копию данных как источник истины.
- `src/ServerScriptService/AbilitySystem/AbilityService.lua` — центральная валидация, энергия, cooldown и антиспам.
- `src/ServerScriptService/AbilitySystem/Abilities/Dash.lua` — серверный рывок.
- `src/ServerScriptService/AbilitySystem/Abilities/Fireball.lua` — серверный снаряд с покадровым raycast, чтобы он не пролетал сквозь тонкие цели.
- `src/ServerScriptService/AbilitySystem/Bootstrap.server.lua` — создание RemoteEvent и запуск системы.
- `src/StarterPlayer/StarterPlayerScripts/AbilityController.client.lua` — клавиатурный ввод и отправка запроса.
- `default.project.json` — карта проекта для Rojo.

## Установка через Rojo

1. Установить [Rojo](https://rojo.space/), если его ещё нет.
2. Открыть терминал в папке `roblox-ability-system`.
3. Выполнить `rojo serve`.
4. Подключить Roblox Studio через плагин Rojo и синхронизировать проект.
5. Запустить Play. Нажать **Q** для рывка и **E** для огненного шара.

## Ручная установка без Rojo

1. В `ReplicatedStorage` создать папку `AbilitySystem` и ModuleScript `AbilityDefinitions`.
2. В `ServerScriptService` создать папку `AbilitySystem`, а в ней `AbilityService`, `Bootstrap` и папку `Abilities` с модулями `Dash` и `Fireball`.
3. В `StarterPlayerScripts` создать LocalScript `AbilityController`.
4. Скопировать содержимое соответствующих файлов. Суффиксы `.server.lua` и `.client.lua` у Rojo означают обычные `Script` и `LocalScript`.
5. `AbilityRemote` вручную создавать не нужно: это безопасно делает серверный `Bootstrap`.

## Как проходит одно нажатие E

1. `AbilityController` видит клавишу E.
2. Клиент отправляет `"Fireball"` и позицию мыши.
3. `AbilityService` проверяет частоту запросов и наличие способности в белом списке.
4. Сервис получает персонажа с сервера и проверяет `Humanoid`/`HumanoidRootPart`.
5. Сервис сверяет серверный cooldown и серверную энергию.
6. Точка проверяется на тип, конечность координат и максимальную дальность.
7. Cooldown резервируется **до** выполнения, чтобы повторный RemoteEvent не создал два снаряда.
8. `Fireball.Execute` создаёт снаряд. Между старой и новой позицией каждый кадр выполняется raycast.
9. При попадании сервер вызывает `Humanoid:TakeDamage(35)`.
10. Только после успешного запуска сервис списывает энергию и отвечает клиенту.

## Как добавить новую способность

1. Добавить определение в `AbilityDefinitions.lua`.
2. Создать серверный ModuleScript в `Abilities` с функцией `Execute(context)`.
3. Подключить модуль к белому списку `abilities` в `Bootstrap.server.lua`.
4. Если нужна особая категория параметров, расширить контекст и **проверить их на сервере** до вызова `Execute`.

Пример минимального интерфейса модуля:

```lua
--!strict

local Heal = {}

function Heal.Execute(context)
	context.Humanoid.Health = math.min(
		context.Humanoid.MaxHealth,
		context.Humanoid.Health + 25
	)
	return true, nil
end

return Heal
```

## Что уже защищено

- неизвестные имена способностей;
- ложные типы аргументов RemoteEvent;
- `NaN` и бесконечные координаты;
- слишком далёкая точка прицеливания;
- применение без живого персонажа;
- обход cooldown;
- недостаток энергии;
- сетевой спам чаще 20 запросов в секунду;
- нанесение урона самому себе;
- утечки таблиц после выхода игрока;
- ошибка отдельной способности не останавливает центральный сервис.

## Что стоит добавить в большой игре

- UI энергии и иконок cooldown;
- поддержку мобильных кнопок и геймпада через `ContextActionService`;
- состояния `Stunned`, `Silenced`, `Casting` и отмену применения;
- анимации и VFX через отдельные клиентские события;
- команды/фракции, чтобы исключить friendly fire;
- DataStore для открытых способностей;
- автоматические тесты бизнес-логики через TestEZ;
- серверную компенсацию задержки для соревновательного PvP.
