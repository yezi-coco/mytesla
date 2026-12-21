# MyTesla PostgreSQL 自动备份脚本（Windows PowerShell 原生压缩，无需额外安装 gzip）
# 建议通过「任务计划程序」设置为每周日凌晨 03:00 自动执行

param(
    [string]$ContainerName = "mytesla-db",
    [string]$DbUser = "teslamate",
    [string]$DbName = "teslamate",
    [string]$BackupDir = "D:\OneDrive\MyTeslaBackups",
    [int]$KeepCount = 12
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -Path $BackupDir)) {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
}

$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$TempSql = Join-Path $BackupDir "teslamate_$Timestamp.sql"
$OutGz = "$TempSql.gz"

Write-Host "[$(Get-Date -Format 's')] 正在导出数据库 $DbName ..."
docker exec $ContainerName pg_dump -U $DbUser -d $DbName --no-owner --no-acl -f "/tmp/backup_$Timestamp.sql"
docker cp "${ContainerName}:/tmp/backup_$Timestamp.sql" $TempSql
docker exec $ContainerName rm -f "/tmp/backup_$Timestamp.sql"

Write-Host "[$(Get-Date -Format 's')] 正在压缩为 $OutGz ..."
$InputStream = [System.IO.File]::OpenRead($TempSql)
$OutputStream = [System.IO.File]::Create($OutGz)
$GZipStream = New-Object System.IO.Compression.GZipStream($OutputStream, [System.IO.Compression.CompressionLevel]::Optimal)
try {
    $InputStream.CopyTo($GZipStream)
} finally {
    $GZipStream.Dispose()
    $OutputStream.Dispose()
    $InputStream.Dispose()
}

Remove-Item -Path $TempSql -Force

# 仅保留最近 $KeepCount 份备份
$OldBackups = Get-ChildItem -Path $BackupDir -Filter "teslamate_*.sql.gz" |
    Sort-Object LastWriteTime -Descending |
    Select-Object -Skip $KeepCount

foreach ($File in $OldBackups) {
    Remove-Item -Path $File.FullName -Force
    Write-Host "已清理旧备份: $($File.Name)"
}

Write-Host "[$(Get-Date -Format 's')] 备份完成: $OutGz"
