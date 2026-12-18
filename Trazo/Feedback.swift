import UIKit
import AudioToolbox

/// Claves de los ajustes de vibración y sonido (se guardan con @AppStorage).
let feedbackHapticsKey = "feedbackHaptics"
let feedbackSoundsKey = "feedbackSounds"

/// Vibración y sonido para los eventos de la app.
///
/// - Con la app abierta se usa `UIImpactFeedbackGenerator`. Apple documenta que esa háptica
///   solo se reproduce con la app en primer plano.
/// - Con la pantalla bloqueada (la carrera sigue grabándose) se usa `AudioServicesPlaySystemSound`
///   con `kSystemSoundID_Vibrate` como respaldo.
/// - Los sonidos usan identificadores de sonidos del sistema. Apple no los documenta oficialmente
///   (solo existen listas de la comunidad); si algún número no existiera, simplemente no suena.
@MainActor
enum Feedback {

    private enum Sound {
        static let start: SystemSoundID = 1113       // begin_record
        static let pause: SystemSoundID = 1057       // Tink
        static let resume: SystemSoundID = 1057      // Tink
        static let finish: SystemSoundID = 1114      // end_record
        static let kilometer: SystemSoundID = 1111   // jbl_confirm
    }

    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)

    private static var hapticsEnabled: Bool {
        UserDefaults.standard.object(forKey: feedbackHapticsKey) as? Bool ?? true
    }

    private static var soundsEnabled: Bool {
        UserDefaults.standard.object(forKey: feedbackSoundsKey) as? Bool ?? true
    }

    private static var appIsInForeground: Bool {
        UIApplication.shared.applicationState == .active
    }

    // MARK: - Rutas

    /// Se añadió un punto a la ruta.
    static func pointAdded() {
        play(haptic: lightGenerator, sound: nil)
    }

    /// Se deshizo el último punto.
    static func pointRemoved() {
        play(haptic: softGenerator, sound: nil)
    }

    /// Se borró toda la ruta.
    static func routeCleared() {
        play(haptic: mediumGenerator, sound: nil)
    }

    /// La ruta se guardó.
    static func routeSaved() {
        play(haptic: mediumGenerator, sound: nil)
    }

    // MARK: - Carrera

    static func runStarted() {
        play(haptic: heavyGenerator, sound: Sound.start)
    }

    static func runPaused() {
        play(haptic: mediumGenerator, sound: Sound.pause)
    }

    static func runResumed() {
        play(haptic: mediumGenerator, sound: Sound.resume)
    }

    static func runFinished() {
        play(haptic: heavyGenerator, sound: Sound.finish, doubleTap: true)
    }

    /// Se completó un kilómetro.
    static func kilometerCompleted() {
        play(haptic: heavyGenerator, sound: Sound.kilometer, doubleTap: true)
    }

    // MARK: - Reproducción

    private static func play(haptic: UIImpactFeedbackGenerator, sound: SystemSoundID?, doubleTap: Bool = false) {
        if hapticsEnabled {
            if appIsInForeground {
                haptic.impactOccurred()
                if doubleTap {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 180_000_000)
                        haptic.impactOccurred()
                    }
                }
            } else {
                // Con la pantalla bloqueada la háptica del sistema no se reproduce; esta vibración sí.
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }

        if soundsEnabled, let sound {
            AudioServicesPlaySystemSound(sound)
        }
    }
}
