--!strict
-- Включаем строгую проверку типов клиентского контроллера.

-- Получаем сервис ввода с клавиатуры.
local UserInputService = game:GetService("UserInputService")
-- Получаем общий ReplicatedStorage.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- Получаем локального игрока.
local Players = game:GetService("Players")

-- Сохраняем локального игрока для доступа к интерфейсу и мыши.
local localPlayer = Players.LocalPlayer
-- Получаем текущую мышь игрока для демонстрационного прицеливания.
local mouse = localPlayer:GetMouse()
-- Находим общую папку системы.
local sharedFolder = ReplicatedStorage:WaitForChild("AbilitySystem")
-- Загружаем общие настройки клавиш.
local definitions = require(sharedFolder:WaitForChild("AbilityDefinitions"))
-- Ждём созданный сервером канал связи.
local remote = sharedFolder:WaitForChild("AbilityRemote") :: RemoteEvent

-- Создаём обратную таблицу: клавиша превращается в имя способности.
local abilityByKey: { [Enum.KeyCode]: string } = {}
-- Перебираем все общие определения.
for abilityName, definition in definitions do
	-- Регистрируем клавишу каждой способности.
	abilityByKey[definition.KeyCode] = abilityName
end

-- Отслеживаем начало ввода игрока.
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	-- Не активируем способности, когда ввод уже использован чатом или интерфейсом.
	if gameProcessed then
		-- Завершаем обработку этого ввода.
		return
	end
	-- Ищем способность, назначенную на нажатую клавишу.
	local abilityName = abilityByKey[input.KeyCode]
	-- Игнорируем клавиши без способности.
	if abilityName == nil then
		-- Завершаем обработку неизвестной клавиши.
		return
	end
	-- Получаем настройки найденной способности.
	local definition = definitions[abilityName]
	-- По умолчанию не передаём точку прицеливания.
	local aimPosition: Vector3? = nil
	-- Добавляем позицию мыши только способности, которой нужно прицеливание.
	if definition.MaxAimDistance > 0 then
		-- Считываем мировую позицию мыши как намерение, а не как доверенный факт.
		aimPosition = mouse.Hit.Position
	end
	-- Просим сервер применить способность; решение всегда остаётся за сервером.
	remote:FireServer(abilityName, aimPosition)
end)

-- Получаем результат серверной проверки для будущего интерфейса.
remote.OnClientEvent:Connect(function(eventName: string, abilityName: string, success: boolean, message: string?, cooldown: number?)
	-- Игнорируем неизвестные типы серверных событий.
	if eventName ~= "Result" then
		-- Завершаем обработку неизвестного события.
		return
	end
	-- Выводим успешный результат в клиентскую консоль разработки.
	if success then
		-- Показываем имя и подтверждённую сервером перезарядку.
		print(`Способность {abilityName} применена; перезарядка: {cooldown or 0} сек.`)
	else
		-- Предупреждаем о безопасной причине отказа.
		warn(`Способность {abilityName} отклонена: {message or "неизвестная причина"}`)
	end
end)
