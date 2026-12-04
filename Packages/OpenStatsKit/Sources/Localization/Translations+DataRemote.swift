// 数据与远程：历史导出、保留时长、指标接口令牌、远程设备。格式同 Translations.swift

extension Translations {
    static let dataRemote = #"""
30 天	30 days
令牌	Token
令牌不对，请在设置里更新这台设备的令牌	Wrong token. Update this device's token in Settings
令牌错误	Wrong token
使用旧令牌的设备会立即无法读取。	Devices using the old token will lose access immediately.
保存	Save
保留时长	Keep for
同一局域网里的设备（平板、旧电脑、电视的浏览器）打开下面的地址，即可实时查看本机监控，适合挂一块监控屏。只接受本机和局域网的访问，开关和端口不随云端设置同步	Devices on the same local network (a tablet, an old computer, a TV browser) can open the address below to watch this Mac live, which suits a wall display. Only this Mac and the local network can connect; the switch and port are not synced to the cloud
名称	Name
在线	Online
地址	Address
地址格式不对	Invalid address
对方拒绝访问	The device refused access
对方的 OpenStats 版本不支持远程监控	This device's OpenStats version does not support remote monitoring
导出	Export
局域网中发现	Found on the local network
开机时长	Uptime
拒绝访问	Access denied
指标接口	Metrics API
显示	Show
更新于 {}	Updated {}
每分钟把主要指标的平均值与峰值写入本机数据库，不上传	Writes the average and peak of the main metrics to a local database every minute. Nothing is uploaded
测试	Test
测试连接	Test Connection
添加	Add
添加设备	Add Device
版本不支持	Unsupported version
生成	Generate
离线	Offline
管理设备	Manage Devices
访问令牌	Access token
还没有远程设备	No remote devices
远程设备	Remote Devices
连接中…	Connecting…
连接超时	Connection timed out
重置	Reset
重置…	Reset…
重置访问令牌？	Reset the access token?
隐藏	Hide
"""#
}
