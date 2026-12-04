import Localization
import SwiftUI

/// 没有定位授权时读不到 Wi-Fi 网络名：给一个按钮申请授权，已拒绝时打开系统设置
struct WiFiNameAccessButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(model.location.state == .denied ? tr("打开定位服务设置") : tr("允许读取")) {
            model.location.request()
        }
        .buttonStyle(DSButtonStyle(kind: .ghost))
    }
}
