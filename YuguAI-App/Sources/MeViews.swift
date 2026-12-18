import SwiftUI
import YuguAIKit

struct MeTab: View {
    @EnvironmentObject var lib: Library
    @State var tutorial = false
    var body: some View {
        NavigationStack {
            List {
                Section("打法") {
                    Picker("持拍手", selection: $lib.rightHanded) { Text("右手").tag(true); Text("左手").tag(false) }
                    Picker("球速单位", selection: $lib.mph) { Text("公里/时").tag(false); Text("英里/时").tag(true) }
                }
                Section {
                    Picker("我站在", selection: $lib.youSide) { Text("左边").tag(0); Text("右边").tag(1); Text("不设").tag(-1) }
                } header: { Text("双打") } footer: { Text("从镜头看，近端两人里你站哪边。只有设了才会标出“你”，语音提示也按这边给；不设时语音默认按右边。") }
                Section("训练") {
                    Toggle("训练时同时录制视频", isOn: $lib.recordTraining).tint(Color.okGreen)
                }
                Section("画面图层") {
                    ForEach(LayerInfo.all) { l in
                        Toggle(isOn: Binding(get: { lib.layerShown(l.layer) }, set: { if $0 != lib.layerShown(l.layer) { lib.toggleLayer(l.layer) } })) { Label(l.layer == .path ? "侧身路线（在球场图上）" : l.name, systemImage: l.icon) }.tint(Color.okGreen)
                    }
                    Button("看教程") { tutorial = true }
                }
                Section("我的视频") {
                    LabeledContent("视频", value: "\(lib.items.count)")
                    LabeledContent("已分析", value: "\(lib.items.filter { $0.analyzed }.count)")
                }
                Section { LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") }
            }
            .navigationTitle("我")
            .fullScreenCover(isPresented: $tutorial) { IntroView { tutorial = false } }
        }
    }
}
