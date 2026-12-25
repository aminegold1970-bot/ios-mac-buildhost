import UIKit
import AVFoundation

/// Plays an original game movie file (H.264 .mp4) in a layer-backed view.
final class MovieView: UIView {
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    private var endObserver: NSObjectProtocol?
    var loop = true
    var onEnded: (() -> Void)?
    var isPlaying: Bool { player.rate != 0 }
    private(set) var moviePath: String = ""

    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var avLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    /// `rel` is a path relative to the movies directory without ".mp4", e.g. "Fam/STANDBY_A_TYPEA_20261014/...".
    init?(movie rel: String, loop: Bool = true, moviesDir: URL? = nil) {
        let base = moviesDir ?? Bundle.main.resourceURL?.appendingPathComponent("bar/movies")
        guard let base = base else { return nil }
        var file = rel
        let fm = FileManager.default
        if loop && fm.fileExists(atPath: base.appendingPathComponent(rel + "_LOOP.mp4").path) {
            file = rel + "_LOOP"
        }
        let url = base.appendingPathComponent(file + ".mp4")
        guard fm.fileExists(atPath: url.path) else { return nil }
        super.init(frame: .zero)
        self.loop = loop
        moviePath = file
        backgroundColor = .black
        avLayer.player = player
        avLayer.videoGravity = .resizeAspect
        avLayer.backgroundColor = UIColor.black.cgColor
        player.isMuted = false
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            if self.loop {
                self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                    self.player.play()
                }
            } else {
                self.onEnded?()
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func setAspectFill(_ fill: Bool) {
        avLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }

    func play() {
        player.play()
    }

    func pause() {
        player.pause()
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func replay() {
        seek(to: 0)
        play()
    }
}
