--!strict
-- Включаем строгую типизацию для серверного сервиса.

-- Получаем сервис игроков.
local Players = game:GetService("Players")
-- Получаем ReplicatedStorage с общими настройками.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Находим общую папку системы способностей.
local sharedFolder = ReplicatedStorage:WaitForChild("AbilitySystem")
-- Загружаем сервером ту же таблицу настроек, которую читает клиент для управления.
local definitions = require(sharedFolder:WaitForChild("AbilityDefinitions"))

-- Описываем контекст, передаваемый отдельным способностям.
type AbilityContext = {
	-- Игрок, прошедший серверную проверку.
	Player: Player,
	-- Текущий персонаж игрока.
	Character: Model,
	-- Корневая деталь персонажа.
	RootPart: BasePart,
	-- Живой гуманоид персонажа.
	Humanoid: Humanoid,
	-- Необязательная проверенная точка прицеливания.
	AimPosition: Vector3?,
}

-- Описываем обязательный интерфейс модуля способности.
type AbilityModule = {
	-- Каждая способность должна иметь функцию Execute.
	Execute: (context: AbilityContext) -> (boolean, string?),
}

-- Описываем внутреннее состояние сервиса.
type Service = {
	-- RemoteEvent, по которому клиент отправляет только намерение применить способность.
	Remote: RemoteEvent,
	-- Серверные реализации, доступные по безопасному строковому идентификатору.
	Abilities: { [string]: AbilityModule },
	-- Момент окончания перезарядки для каждой способности каждого игрока.
	Cooldowns: { [Player]: { [string]: number } },
	-- Время последнего сетевого запроса игрока для защиты от спама.
	LastRequestAt: { [Player]: number },
}

-- Создаём таблицу класса сервиса.
local AbilityService = {}
-- Направляем поиск методов экземпляра в таблицу класса.
AbilityService.__index = AbilityService

-- Проверяем, что число не является NaN или бесконечностью.
local function isFiniteNumber(value: number): boolean
	-- NaN не равен самому себе, а бесконечность имеет бесконечный модуль.
	return value == value and math.abs(value) < math.huge
end

-- Проверяем Vector3, полученный через сеть.
local function isFiniteVector3(value: Vector3): boolean
	-- Требуем конечность каждой координаты отдельно.
	return isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

-- Создаём новый экземпляр сервиса.
function AbilityService.new(remote: RemoteEvent, abilities: { [string]: AbilityModule }): Service
	-- Создаём таблицу состояния с метатаблицей методов.
	local self = setmetatable({}, AbilityService) :: any
	-- Сохраняем RemoteEvent для ответов и подписки.
	self.Remote = remote
	-- Сохраняем белый список серверных реализаций.
	self.Abilities = abilities
	-- Создаём хранилище серверных перезарядок.
	self.Cooldowns = {}
	-- Создаём хранилище антиспам-времени.
	self.LastRequestAt = {}
	-- Возвращаем готовый экземпляр сервиса.
	return self
end

-- Подготавливаем игрока и его энергию.
function AbilityService:_setupPlayer(player: Player)
	-- Устанавливаем максимальную энергию как реплицируемый Attribute.
	player:SetAttribute("MaxEnergy", 100)
	-- Полностью восстанавливаем энергию при входе.
	player:SetAttribute("Energy", 100)
	-- Создаём отдельную таблицу перезарядок игрока.
	self.Cooldowns[player] = {}
end

-- Удаляем ссылки на ушедшего игрока, предотвращая утечку памяти.
function AbilityService:_cleanupPlayer(player: Player)
	-- Удаляем перезарядки игрока.
	self.Cooldowns[player] = nil
	-- Удаляем состояние сетевого антиспама.
	self.LastRequestAt[player] = nil
end

-- Отправляем результат применения только запросившему клиенту.
function AbilityService:_sendResult(player: Player, abilityName: string, success: boolean, message: string?, cooldown: number?)
	-- Передаём клиенту нормализованные данные для интерфейса.
	self.Remote:FireClient(player, "Result", abilityName, success, message, cooldown)
end

-- Обрабатываем недоверенный запрос клиента.
function AbilityService:_onRequest(player: Player, abilityNameValue: any, aimPositionValue: any)
	-- Запоминаем серверное монотонное время запроса.
	local now = os.clock()
	-- Получаем время предыдущего запроса или ноль.
	local lastRequestAt = self.LastRequestAt[player] or 0
	-- Отбрасываем запросы чаще двадцати раз в секунду без ответа, чтобы не усиливать спам.
	if now - lastRequestAt < 0.05 then
		-- Завершаем обработку подозрительно частого запроса.
		return
	end
	-- Сохраняем время запроса до остальных проверок.
	self.LastRequestAt[player] = now

	-- Не доверяем типу имени, пришедшему через RemoteEvent.
	if typeof(abilityNameValue) ~= "string" then
		-- Завершаем обработку данных неправильного типа.
		return
	end
	-- После проверки типа используем значение как строку.
	local abilityName = abilityNameValue :: string
	-- Ищем настройки только в серверном белом списке.
	local definition = definitions[abilityName]
	-- Ищем реализацию только в серверном белом списке.
	local ability = self.Abilities[abilityName]
	-- Отклоняем неизвестную или не реализованную способность.
	if definition == nil or ability == nil then
		-- Отправляем безопасное сообщение без внутренних подробностей.
		self:_sendResult(player, abilityName, false, "Неизвестная способность", nil)
		-- Завершаем обработку неизвестной способности.
		return
	end

	-- Получаем серверный персонаж, не принимая его от клиента.
	local character = player.Character
	-- Отклоняем запрос игрока без персонажа.
	if character == nil then
		-- Сообщаем клиенту причину отказа.
		self:_sendResult(player, abilityName, false, "Персонаж ещё не готов", nil)
		-- Завершаем обработку.
		return
	end
	-- Ищем гуманоид внутри серверного персонажа.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	-- Ищем корневую деталь и одновременно проверяем её класс.
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	-- Отклоняем мёртвого или не полностью загруженного персонажа.
	if humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
		-- Сообщаем клиенту, что сейчас применять способность нельзя.
		self:_sendResult(player, abilityName, false, "Способность сейчас недоступна", nil)
		-- Завершаем обработку.
		return
	end

	-- Получаем таблицу перезарядок, созданную при подключении игрока.
	local playerCooldowns = self.Cooldowns[player]
	-- Восстанавливаем таблицу на случай редкой гонки инициализации.
	if playerCooldowns == nil then
		-- Создаём пустую таблицу перезарядок.
		playerCooldowns = {}
		-- Сохраняем восстановленную таблицу.
		self.Cooldowns[player] = playerCooldowns
	end
	-- Получаем время окончания текущей перезарядки.
	local cooldownEndsAt = playerCooldowns[abilityName] or 0
	-- Проверяем перезарядку по серверному времени.
	if cooldownEndsAt > now then
		-- Отправляем оставшееся время для интерфейса.
		self:_sendResult(player, abilityName, false, "Способность перезаряжается", cooldownEndsAt - now)
		-- Не запускаем способность раньше времени.
		return
	end

	-- Получаем серверное значение энергии или ноль при повреждённом Attribute.
	local energyAttribute = player:GetAttribute("Energy")
	-- Принимаем энергию только числового типа.
	local energy = if typeof(energyAttribute) == "number" then energyAttribute else 0
	-- Проверяем достаточность ресурса на сервере.
	if energy < definition.EnergyCost then
		-- Сообщаем клиенту о нехватке энергии.
		self:_sendResult(player, abilityName, false, "Недостаточно энергии", nil)
		-- Завершаем обработку без списания.
		return
	end

	-- По умолчанию способность не получает точку прицеливания.
	local aimPosition: Vector3? = nil
	-- Проверяем точку только для способностей, которым она действительно нужна.
	if definition.MaxAimDistance > 0 then
		-- Отклоняем неверный сетевой тип точки.
		if typeof(aimPositionValue) ~= "Vector3" then
			-- Сообщаем о некорректном прицеливании.
			self:_sendResult(player, abilityName, false, "Некорректная точка прицеливания", nil)
			-- Завершаем обработку.
			return
		end
		-- После проверки типа сохраняем Vector3.
		aimPosition = aimPositionValue :: Vector3
		-- Проверяем конечность координат и разрешённую сервером дальность.
		if not isFiniteVector3(aimPosition) or (aimPosition - rootPart.Position).Magnitude > definition.MaxAimDistance then
			-- Сообщаем о выходе точки за допустимые пределы.
			self:_sendResult(player, abilityName, false, "Цель находится слишком далеко", nil)
			-- Завершаем обработку.
			return
		end
	end

	-- Резервируем перезарядку до Execute, не позволяя повторному запросу обойти проверку.
	playerCooldowns[abilityName] = now + definition.Cooldown
	-- Собираем только проверенный сервером контекст.
	local context: AbilityContext = {
		-- Передаём настоящего игрока события OnServerEvent.
		Player = player,
		-- Передаём его серверный персонаж.
		Character = character,
		-- Передаём проверенную корневую деталь.
		RootPart = rootPart,
		-- Передаём живой гуманоид.
		Humanoid = humanoid,
		-- Передаём проверенную или отсутствующую точку.
		AimPosition = aimPosition,
	}
	-- Защищаем главный сервис от ошибки внутри конкретной способности.
	local callSucceeded, abilitySucceeded, failureReason = pcall(ability.Execute, context)
	-- Обрабатываем исключение или контролируемый отказ способности.
	if not callSucceeded or not abilitySucceeded then
		-- Откатываем зарезервированную перезарядку.
		playerCooldowns[abilityName] = nil
		-- Записываем исключение только в серверный лог, не раскрывая его клиенту.
		if not callSucceeded then
			-- Выводим имя способности и техническую ошибку для разработчика.
			warn(`Ability {abilityName} failed: {tostring(abilitySucceeded)}`)
		end
		-- Отправляем игроку безопасную причину контролируемого отказа.
		self:_sendResult(player, abilityName, false, failureReason or "Не удалось применить способность", nil)
		-- Завершаем обработку без расхода энергии.
		return
	end

	-- Списываем энергию только после успешного запуска серверной логики.
	player:SetAttribute("Energy", math.max(0, energy - definition.EnergyCost))
	-- Подтверждаем клиенту успех и точную длительность перезарядки.
	self:_sendResult(player, abilityName, true, nil, definition.Cooldown)
end

-- Запускаем подключения и восстановление энергии.
function AbilityService:Start()
	-- Подготавливаем игроков, которые могли войти до запуска скрипта.
	for _, player in Players:GetPlayers() do
		-- Инициализируем состояние найденного игрока.
		self:_setupPlayer(player)
	end
	-- Инициализируем каждого нового игрока.
	Players.PlayerAdded:Connect(function(player: Player)
		-- Создаём его ресурс и таблицу перезарядок.
		self:_setupPlayer(player)
	end)
	-- Очищаем состояние каждого вышедшего игрока.
	Players.PlayerRemoving:Connect(function(player: Player)
		-- Удаляем серверные ссылки на игрока.
		self:_cleanupPlayer(player)
	end)
	-- Принимаем запросы применения способности.
	self.Remote.OnServerEvent:Connect(function(player: Player, abilityName: any, aimPosition: any)
		-- Передаём недоверенные аргументы единому валидатору.
		self:_onRequest(player, abilityName, aimPosition)
	end)
	-- Запускаем отдельную задачу восстановления энергии.
	task.spawn(function()
		-- Повторяем восстановление, пока работает сервер.
		while true do
			-- Ждём четверть секунды, не блокируя другие скрипты.
			task.wait(0.25)
			-- Обновляем ресурс всех подключённых игроков.
			for _, player in Players:GetPlayers() do
				-- Получаем текущее значение энергии.
				local currentAttribute = player:GetAttribute("Energy")
				-- Получаем максимальное значение энергии.
				local maximumAttribute = player:GetAttribute("MaxEnergy")
				-- Продолжаем только при корректных числовых Attributes.
				if typeof(currentAttribute) == "number" and typeof(maximumAttribute) == "number" then
					-- Восстанавливаем 5 единиц в секунду, то есть 1,25 за четверть секунды.
					player:SetAttribute("Energy", math.min(maximumAttribute, currentAttribute + 1.25))
				end
			end
		end
	end)
end

-- Возвращаем класс сервиса.
return AbilityService
