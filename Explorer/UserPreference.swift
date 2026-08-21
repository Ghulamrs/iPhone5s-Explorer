//
//  UserPreference.swift
//  Explorer
//
//  Created by G. R. Akhtar on 03/11/2025.
//

import Foundation
import UIKit
import GoogleMaps

infix operator ==
infix operator !=

final class UserPreference {
    static var url = "https://idzeropoint.com"  // http://52.7.204.47 // October 19, 2025
    static var shared = UserPreference()
    // The device roll is not kept here any more. It listed ids 3 to 8 with
    // names compiled into the app, and the server disagreed with all of it -
    // 3 is iPhoneXI there, not iPhone. setCLLocationi.php answers an empty lox
    // with the caller's visible peers and their real names, so that is where
    // the map gets them.


    static let colors: [UIColor] = [
        .red, .cyan, UIColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1), .purple, .orange,
        UIColor(red: 1.0, green: 1.0, blue: 0.3, alpha: 1),
        UIColor(red: 0.6, green: 0.5, blue: 0.3, alpha: 1),
        UIColor(red: 0.35, green: 0.78, blue: 0.98, alpha: 1), .magenta, .blue
    ]

    func saveCoordinate(_ coord: CLLocationCoordinate2D) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(coord) {
            UserDefaults.standard.set(data, forKey: "lastLocation")
        }
    }
    
    func loadCoordinate() -> Optional<CLLocation> {
        if let data = UserDefaults.standard.data(forKey: "lastLocation") {
            let decoder = JSONDecoder()
            if let loc = try? decoder.decode(CLLocationCoordinate2D.self, from: data) {
                let endcodeStringLocations = String(data: data, encoding: .utf8)!
                print(endcodeStringLocations)
                return CLLocation(latitude: loc.latitude, longitude: loc.longitude)
            }
        }
        return nil
    }
}
