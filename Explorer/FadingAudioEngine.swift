//
//  FadingAudioEngine.swift
//  Explorer
//
//  Created by G. R. Akhtar on 17/01/2026.
//  Co-pilot generated class used to play signature tune at the start

import AVFoundation

final class FadingAudioEngine: NSObject, AVAudioPlayerDelegate {

    private var player: AVAudioPlayer?
    private var fadeTimer: Timer?
    private var driverTimer: Timer?
    private var fadeDuration: TimeInterval = 0
    private var fadeSteps = 40
    private var fadeDelta: Float = 0
    private var isFading = false

    override init() {
        super.init()
        configureAudioSession()
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            print("Audio session error:", error)
        }
    }

    func load(url: URL) throws {
        stop()
        player = try AVAudioPlayer(contentsOf: url)
        player?.delegate = self
        player?.prepareToPlay()
    }

    func playWithAutoFadeOut(fadeOutDuration: TimeInterval = 7.0) {
        guard let p = player else {
            print("No player loaded")
            return
        }

        fadeDuration = fadeOutDuration
        p.volume = 0.1

        //print("Duration:", p.duration)
        p.play()
        //print("isPlaying:", p.isPlaying)

        startDriver()
    }

    func stop() {
        fadeTimer?.invalidate()
        driverTimer?.invalidate()
        fadeTimer = nil
        driverTimer = nil
        isFading = false
        player?.stop()
    }

    private func startDriver() {
        guard player != nil else { return }

        driverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] t in
            guard let self = self, let p = self.player else {
                t.invalidate()
                return
            }

            let remaining = p.duration - p.currentTime
            if remaining <= self.fadeDuration, !self.isFading {
                t.invalidate()
                self.beginFadeOut()
            }
        }
    }

    private func beginFadeOut() {
        guard let p = player else { return }

        isFading = true
        fadeDelta = p.volume / Float(fadeSteps)
        let interval = fadeDuration / Double(fadeSteps)

        fadeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self, let p = self.player else {
                timer.invalidate()
                return
            }

            if p.volume > 0 {
                p.volume -= self.fadeDelta
            } else {
                timer.invalidate()
                self.stop()
            }
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        stop()
    }
}

