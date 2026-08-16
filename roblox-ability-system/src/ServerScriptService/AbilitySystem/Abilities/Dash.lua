--!strict
-- Включаем строгую проверку типов Luau.

-- Создаём таблицу, которая станет модулем способности.
local Dash = {}

-- Описываем данные, которые сервис передаёт реализации способности.
export type Context = {
	-- Игрок, запросивший применение.
	Player: Player,
	-- Живой персонаж игрока.
	Character: Model,
	-- Корневая деталь персонажа.
	RootPart: BasePart,
	-- Гуманоид персонажа.
	Humanoid: Humanoid,
	-- Необязательная подтверждённая сервером точка прицеливания.
	AimPosition: Vector3?,
}

-- Выполняем рывок и возвращаем, удалось ли применить способность.
function Dash.Execute(context: Context): (boolean, string?)
	-- Берём направление взгляда персонажа.
	local lookVector = context.RootPart.CFrame.LookVector
	-- Сохраняем вертикальную скорость, чтобы рывок не ломал прыжок и падение.
	local verticalVelocity = context.RootPart.AssemblyLinearVelocity.Y
	-- Задаём безопасную серверную скорость вперёд и оставляем прежнюю вертикальную скорость.
	context.RootPart.AssemblyLinearVelocity = Vector3.new(lookVector.X * 85, verticalVelocity, lookVector.Z * 85)
	-- Сообщаем сервису, что применение прошло успешно.
	return true, nil
end

-- Возвращаем модуль рывка.
return Dash
