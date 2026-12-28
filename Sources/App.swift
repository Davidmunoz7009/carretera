import SwiftUI
import SceneKit

@main
struct CarreteraApp: App {
    var body: some Scene { WindowGroup { ContentView().statusBarHidden() } }
}

struct GameView: UIViewRepresentable {
    let game: Game
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = game.scene
        v.pointOfView = game.camera
        v.delegate = game
        v.antialiasingMode = .multisampling2X
        v.preferredFramesPerSecond = 60
        v.rendersContinuously = true
        v.isPlaying = true
        return v
    }
    func updateUIView(_ v: SCNView, context: Context) {}
}

struct ContentView: View {
    @StateObject var game = Game()
    @State private var angle = 0.0
    @State private var tilt = false

    var body: some View {
        ZStack {
            GameView(game: game).ignoresSafeArea()
            VStack {
                HStack {
                    Text("\(game.speedText) km/h").font(.title.bold().italic())
                    Spacer()
                    Text("❤️ \(game.health)  ⚡️ \(game.nitro)  📍 \(game.metres) m").bold()
                    Spacer()
                    Button(tilt ? "GIRO: ON" : "GIRO: OFF") { tilt.toggle(); game.input.tilt = tilt }
                        .buttonStyle(.borderedProminent)
                }
                Text(game.message).font(.title2.bold())
                Spacer()
                HStack(alignment: .bottom) {
                    wheel.opacity(tilt ? 0.25 : 1)
                    Spacer()
                    pedal("NITRO", .cyan) { game.input.nitro = $0 }
                    pedal("FRENO", .red) { game.input.brake = $0 }
                    pedal("GAS", .green) { game.input.gas = $0 }
                }
            }
            .foregroundColor(.white).shadow(radius: 3).padding()
            if !game.over.isEmpty {
                VStack(spacing: 16) {
                    Text(game.over).font(.largeTitle.bold())
                    Button("Volver a jugar") { game.restart = true }.buttonStyle(.borderedProminent)
                }
                .padding(32).background(.ultraThinMaterial).cornerRadius(20)
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }

    var wheel: some View {
        ZStack {
            Circle().stroke(Color.black.opacity(0.75), lineWidth: 16)
            Capsule().frame(width: 110, height: 10)
            Capsule().frame(width: 10, height: 52).offset(y: 28)
            Circle().frame(width: 34, height: 34)
        }
        .frame(width: 120, height: 120)
        .contentShape(Circle())
        .rotationEffect(.degrees(angle))
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { g in
                angle = max(-120, min(120, Double(g.translation.width) * 1.6))
                game.input.wheel = Float(angle / 120)
            }
            .onEnded { _ in angle = 0; game.input.wheel = 0 })
    }

    func pedal(_ text: String, _ color: Color, _ set: @escaping (Bool) -> Void) -> some View {
        Text(text).font(.headline)
            .frame(width: 76, height: 96)
            .background(color.opacity(0.6)).cornerRadius(18)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in set(true) }
                .onEnded { _ in set(false) })
    }
}
