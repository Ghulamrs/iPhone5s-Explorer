//
//  AppDelegate.swift
//  Explorer
//
//  Created by G. R. Akhtar on 03/11/2025.
//

import AVKit
import UIKit
import GoogleMaps
import AudioToolbox

// @UIApplicationMain rather than @main: iOS 12 has no scene machinery,
// so the app runs the classic delegate-and-window lifecycle.
@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {
    
    var player: AVAudioPlayer!
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if let apiKey = Bundle.main.object(forInfoDictionaryKey: "GoogleMapsAPIKey") as? String {
            GMSServices.provideAPIKey(apiKey)
        }
        return true
    }
    
    func playSound() {
        AudioServicesPlaySystemSound(1158)
    }
}

