--!strict
-- Включаем строгую проверку типов загрузочного серверного скрипта.

-- Получаем ReplicatedStorage для общего RemoteEvent.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- Находим общую папку, созданную структурой проекта.
local sharedFolder = ReplicatedStorage:WaitForChild("AbilitySystem")

-- Ищем ранее созданный RemoteEvent, чтобы Studio-перезапуск не создавал дубликат.
local existingRemote = sharedFolder:FindFirstChild("AbilityRemote")
-- Объявляем переменную точного типа RemoteEvent.
local remote: RemoteEvent
-- Проверяем, что найденный объект действительно является RemoteEvent.
if existingRemote ~= nil and existingRemote:IsA("RemoteEvent") then
	-- Используем существующий RemoteEvent.
	remote = existingRemote
else
	-- Создаём RemoteEvent на сервере, чтобы клиент не контролировал его существование.
	remote = Instance.new("RemoteEvent")
	-- Даём каналу связи стабильное имя.
	remote.Name = "AbilityRemote"
	-- Реплицируем канал клиентам через общую папку.
	remote.Parent = sharedFolder
end

-- Загружаем класс центрального сервиса.
local AbilityService = require(script.Parent:WaitForChild("AbilityService"))
-- Находим папку отдельных серверных реализаций.
local abilitiesFolder = script.Parent:WaitForChild("Abilities")
-- Собираем белый список доступных способностей.
local abilities = {
	-- Подключаем реализацию рывка.
	Dash = require(abilitiesFolder:WaitForChild("Dash")),
	-- Подключаем реализацию огненного шара.
	Fireball = require(abilitiesFolder:WaitForChild("Fireball")),
}

-- Создаём центральный сервис с каналом и белым списком.
local service = AbilityService.new(remote, abilities)
-- Запускаем обработку игроков, запросов и энергии.
service:Start()
