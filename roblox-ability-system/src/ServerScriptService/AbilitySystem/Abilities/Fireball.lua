--!strict
-- Включаем строгую проверку типов Luau.

-- Получаем сервис кадров для серверного движения снаряда.
local RunService = game:GetService("RunService")
-- Получаем Debris для гарантированного удаления временных объектов.
local Debris = game:GetService("Debris")

-- Создаём таблицу модуля огненного шара.
local Fireball = {}

-- Описываем получаемый от сервиса контекст.
export type Context = {
	-- Игрок-владелец снаряда.
	Player: Player,
	-- Персонаж, выпустивший снаряд.
	Character: Model,
	-- Корневая деталь персонажа.
	RootPart: BasePart,
	-- Живой гуманоид владельца.
	Humanoid: Humanoid,
	-- Проверенная сервисом точка прицеливания.
	AimPosition: Vector3?,
}

-- Выполняем огненный шар и возвращаем результат сервису.
function Fireball.Execute(context: Context): (boolean, string?)
	-- Отклоняем применение без точки прицеливания.
	if context.AimPosition == nil then
		-- Возвращаем понятную внутреннюю причину отказа.
		return false, "Missing aim position"
	end

	-- Вычисляем стартовую позицию немного перед персонажем.
	local origin = context.RootPart.Position + context.RootPart.CFrame.LookVector * 3 + Vector3.new(0, 1.5, 0)
	-- Вычисляем ненормализованное направление к мыши.
	local offset = context.AimPosition - origin
	-- Не создаём снаряд, если направление практически нулевое.
	if offset.Magnitude < 0.01 then
		-- Сообщаем сервису о некорректном направлении.
		return false, "Aim position is too close"
	end

	-- Нормализуем направление, чтобы скорость не зависела от дальности мыши.
	local direction = offset.Unit
	-- Создаём видимую сферу снаряда на сервере.
	local projectile = Instance.new("Part")
	-- Даём объекту понятное имя для отладки в Explorer.
	projectile.Name = "FireballProjectile"
	-- Устанавливаем сферическую форму.
	projectile.Shape = Enum.PartType.Ball
	-- Устанавливаем размер снаряда.
	projectile.Size = Vector3.new(1.5, 1.5, 1.5)
	-- Используем неоновый материал для свечения.
	projectile.Material = Enum.Material.Neon
	-- Красим снаряд в оранжевый цвет.
	projectile.Color = Color3.fromRGB(255, 105, 25)
	-- Отключаем столкновения, потому что попадания проверяет серверный raycast.
	projectile.CanCollide = false
	-- Отключаем запросы пространственных пересечений для небольшой экономии.
	projectile.CanQuery = false
	-- Закрепляем снаряд, так как перемещаем его вручную и предсказуемо.
	projectile.Anchored = true
	-- Ставим снаряд в стартовую позицию.
	projectile.Position = origin
	-- Помещаем снаряд в игровой мир.
	projectile.Parent = workspace
	-- Планируем аварийное удаление снаряда через 5 секунд.
	Debris:AddItem(projectile, 5)

	-- Создаём параметры серверного raycast.
	local raycastParams = RaycastParams.new()
	-- Исключаем персонажа владельца и сам снаряд из проверки попаданий.
	raycastParams.FilterDescendantsInstances = { context.Character, projectile }
	-- Указываем, что список выше является списком исключений.
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	-- Игнорируем воду Terrain при поиске попадания.
	raycastParams.IgnoreWater = true

	-- Задаём скорость снаряда в студах в секунду.
	local speed = 110
	-- Запоминаем уже пройденное расстояние.
	local travelled = 0
	-- Ограничиваем максимальную дальность снаряда.
	local maxDistance = 300
	-- Объявляем соединение заранее, чтобы отключить его внутри callback.
	local heartbeatConnection: RBXScriptConnection?

	-- Создаём локальную функцию безопасного уничтожения снаряда.
	local function destroyProjectile()
		-- Проверяем, существует ли соединение обновления.
		if heartbeatConnection ~= nil then
			-- Останавливаем дальнейшие обновления снаряда.
			heartbeatConnection:Disconnect()
			-- Убираем ссылку, чтобы повторный вызов был безопасен.
			heartbeatConnection = nil
		end
		-- Проверяем, не был ли объект уже уничтожен Debris.
		if projectile.Parent ~= nil then
			-- Уничтожаем визуальный объект снаряда.
			projectile:Destroy()
		end
	end

	-- Подписываемся на каждый серверный физический кадр.
	heartbeatConnection = RunService.Heartbeat:Connect(function(deltaTime: number)
		-- Прекращаем обработку, если снаряд уже удалён извне.
		if projectile.Parent == nil then
			-- Отключаем оставшееся соединение.
			destroyProjectile()
			-- Выходим из текущего callback.
			return
		end

		-- Вычисляем перемещение с учётом времени кадра.
		local displacement = direction * speed * deltaTime
		-- Проверяем весь отрезок движения raycast-лучом, чтобы не пролететь сквозь цель.
		local result = workspace:Raycast(projectile.Position, displacement, raycastParams)
		-- Обрабатываем найденное столкновение.
		if result ~= nil then
			-- Ищем модель, которой принадлежит задетая деталь.
			local hitModel = result.Instance:FindFirstAncestorOfClass("Model")
			-- Ищем гуманоид только внутри найденной модели.
			local hitHumanoid = if hitModel ~= nil then hitModel:FindFirstChildOfClass("Humanoid") else nil
			-- Наносим урон только живому чужому гуманоиду.
			if hitHumanoid ~= nil and hitHumanoid.Health > 0 and hitModel ~= context.Character then
				-- Сервер авторитетно наносит фиксированный урон.
				hitHumanoid:TakeDamage(35)
			end
			-- Удаляем снаряд при любом столкновении с миром или персонажем.
			destroyProjectile()
			-- Завершаем обработку текущего кадра.
			return
		end

		-- Перемещаем снаряд в новую позицию при отсутствии столкновения.
		projectile.Position += displacement
		-- Увеличиваем счётчик пройденного расстояния.
		travelled += displacement.Magnitude
		-- Проверяем достижение ограничения дальности.
		if travelled >= maxDistance then
			-- Удаляем снаряд, который улетел слишком далеко.
			destroyProjectile()
		end
	end)

	-- Сообщаем сервису об успешном запуске снаряда.
	return true, nil
end

-- Возвращаем модуль огненного шара.
return Fireball
