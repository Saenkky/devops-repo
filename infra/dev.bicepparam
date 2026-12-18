using 'main.bicep'

// Your name, once. The names below are built from it.
var name = 'saenkky'

param planName = 'asp-waypoint-${name}'
param planSku = 'B1'
param appName = 'app-waypoint-${name}'
param linuxFxVersion = 'NODE|24-lts'