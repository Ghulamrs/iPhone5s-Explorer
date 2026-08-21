//
//  Location-Datatypes.swift
//  Explorer:
//
//  Created by G. R. Akhtar on 08/11/2025.
//  Copyright © 2025 Home. All rights reserved.
//

import Foundation
import CoreLocation
import UIKit

// Base URL for the server
let urlPath = "https://idzeropoint.com"

// Specify the decimal place to round to using an enum
public enum RoundingPrecision {
    case ones
    case tenths
    case hundredths
    case thousandths
    case millionths
    case tenmillionths
    case billionths
}

// Round to the specific decimal place
public func preciseRound(_ value: Double, precision: RoundingPrecision = .ones) -> Double {
    switch precision {
    case .ones:
        return round(value)
    case .tenths:
        return round(value * 10) / 10.0
    case .hundredths:
        return round(value * 100) / 100.0
    case .thousandths:
        return round(value * 1000) / 1000.0
    case .millionths:
        return round(value * 1000000) / 1000000.0
    case .tenmillionths:
        return round(value * 10000000) / 10000000.0
    case .billionths:
        return round(value * 1000000000) / 1000000000.0
    }
}

// MARK: 1
// For use in CLLocation and Location
extension CLLocationCoordinate2D: Codable {
    enum CodingKeys: String, CodingKey {
        case la
        case lo
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let latitude  = try container.decode(CLLocationDegrees.self, forKey: .la)
        let longitude = try container.decode(CLLocationDegrees.self, forKey: .lo)
        self.init(latitude: latitude, longitude: longitude)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(preciseRound(latitude,  precision: .billionths), forKey: .la)
        try container.encode(preciseRound(longitude, precision: .billionths), forKey: .lo)
    }
    
    public var decryptedCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    public func distance(from location: CLLocationCoordinate2D) -> CLLocationDistance {
        return CLLocation(latitude: self.latitude, longitude: self.longitude).distance(from: CLLocation(latitude: location.latitude, longitude: location.longitude))
    }
    
    public static func == (lhs: CLLocationCoordinate2D, rhs: CLLocationCoordinate2D) -> Bool {
        let epsilon = 2.6949e-04  // 30 m
        return abs(lhs.latitude - rhs.latitude) < epsilon &&
                abs(lhs.longitude - rhs.longitude) < epsilon
    }
}

// MARK: 2
// For use in sending data to Website url
extension CLLocation: Encodable {
    enum CodingKeys: String, CodingKey {
        case coe, alt, ha, va, cou, ca, sp, sa, ti
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(coordinate, forKey: .coe)
        try container.encode(preciseRound(altitude,           precision:      .tenths), forKey: .alt)
        try container.encode(preciseRound(horizontalAccuracy, precision:        .ones), forKey: .ha)
        try container.encode(preciseRound(verticalAccuracy,   precision:        .ones), forKey: .va)
        try container.encode(preciseRound(course,             precision:      .tenths), forKey: .cou)
        try container.encode(preciseRound(courseAccuracyCompat, precision:  .hundredths), forKey: .ca)
        try container.encode(preciseRound(speed,              precision: .thousandths), forKey: .sp)
        try container.encode(preciseRound(speedAccuracy,      precision:  .hundredths), forKey: .sa)
        try container.encode(preciseRound(timestamp.timeIntervalSince1970, precision:  .hundredths), forKey: .ti)
//        try container.encode(timestamp.timeIntervalSince1970, forKey: .ti)
    }
    convenience init(loc: CLLocation) {
        if #available(iOS 13.4, *) {
            self.init(coordinate: loc.coordinate, altitude: loc.altitude, horizontalAccuracy: loc.horizontalAccuracy, verticalAccuracy: loc.verticalAccuracy, course: loc.course, courseAccuracy: loc.courseAccuracy, speed: loc.speed, speedAccuracy: loc.speedAccuracy, timestamp: loc.timestamp)
        } else {
            self.init(coordinate: loc.coordinate, altitude: loc.altitude, horizontalAccuracy: loc.horizontalAccuracy, verticalAccuracy: loc.verticalAccuracy, course: loc.course, speed: loc.speed, timestamp: loc.timestamp)
        }
    }

    // Core Location grew courseAccuracy, and the initialiser that carries it,
    // in iOS 13.4. A 5s runs 12.5 and simply has no such reading, so it reports
    // the -1 Core Location itself uses to mean "no valid accuracy" rather than
    // inventing a number.
    var courseAccuracyCompat: Double {
        if #available(iOS 13.4, *) { return courseAccuracy }
        return -1
    }

    static func make(coordinate: CLLocationCoordinate2D, altitude: CLLocationDistance,
                     horizontalAccuracy: CLLocationAccuracy, verticalAccuracy: CLLocationAccuracy,
                     course: CLLocationDirection, courseAccuracy: Double,
                     speed: CLLocationSpeed, speedAccuracy: Double,
                     timestamp: Date) -> CLLocation {
        if #available(iOS 13.4, *) {
            return CLLocation(coordinate: coordinate, altitude: altitude,
                              horizontalAccuracy: horizontalAccuracy, verticalAccuracy: verticalAccuracy,
                              course: course, courseAccuracy: courseAccuracy,
                              speed: speed, speedAccuracy: speedAccuracy, timestamp: timestamp)
        }
        // The older initialiser cannot carry the two accuracy figures, so they
        // are dropped here rather than faked.
        return CLLocation(coordinate: coordinate, altitude: altitude,
                          horizontalAccuracy: horizontalAccuracy, verticalAccuracy: verticalAccuracy,
                          course: course, speed: speed, timestamp: timestamp)
    }
 
    static var zero1 = CLLocation(coordinate: CLLocationCoordinate2DMake(33.693800, 73.065200), altitude: 520, horizontalAccuracy: 10, verticalAccuracy: 4, timestamp: Date(timeIntervalSince1970: 0))

    static func ==(left: CLLocation, right: CLLocation) -> Bool {
        let epsilon = 2.6949e-04  // 30 m
        return (abs(left.coordinate.latitude - right.coordinate.latitude) < epsilon &&
                abs(left.coordinate.longitude - right.coordinate.longitude) < epsilon)
    }
    
    static func !=(left: CLLocation, right: CLLocation) -> Bool {
        return  !( left == right)
    }
}

// MARK: 3
// CLLRelayAndRequest is used to send data and last received update vector
//
class CLLRelayAndRequest: Encodable {
    var pid: UInt32
    var lox: [CLLocation]
    var tid: [String: UInt] // [String(id): uid] // last received update vector
    // The bearer token from appAuth.php, read from the Keychain as the packet
    // is built. pid alone is only what the sender claims to be; this is the
    // part the server can check, and setCLLocationi.php prefers it - it sets
    // $pid from the token and treats the body's pid as a claim to verify.
    // Empty until this device has signed in, which the endpoint still accepts
    // today and will stop accepting at stage two.
    var token: String

    enum CodingKeys: String, CodingKey {
        case pid
        case lox
        case tid
        case token
    }

    init(pid: UInt32, loc: [CLLocation], tid: [String: UInt]) {
        self.pid = pid
        self.lox = loc
        self.tid = tid
        self.token = DeviceSession.token
    }

    init(pid: UInt32, loc: [CLLocation]) {
        self.pid = pid
        self.lox = loc
        self.tid = [:]
        self.token = DeviceSession.token
    }

    convenience init(pid: UInt32) {
        self.init(pid: pid, loc: [])
    }
}

// MARK: 4
// CLLResponse  To Receive Location from URL
class CLLResponse: Codable, Equatable {
    var id:         UInt
    var name:       String?
    var coordinate: CLLocationCoordinate2D
    var uid:        UInt
    
    enum CodingKeys: String, CodingKey { case id, name, coe, uid }

    init(id: UInt, name: String?, coordinate: CLLocationCoordinate2D, uid: UInt = 0) {
        self.id   = id
        self.name = name
        self.coordinate = coordinate
        self.uid  = uid
    }

    convenience init(id: UInt, name: String?, coordinate: CLLocationCoordinate2D) {
        self.init(id: id, name: name, coordinate: coordinate, uid: 0)
    }

    required convenience init(from decoder: Decoder) throws {
        let container  = try decoder.container(keyedBy: CodingKeys.self)
        let id         = try container.decode(UInt.self,                   forKey: .id)
        let name       = try container.decodeIfPresent(String.self,        forKey: .name)
        let coordinate = try container.decode(CLLocationCoordinate2D.self, forKey: .coe)
        let uid        = try container.decode(UInt.self,                   forKey: .uid)
        self.init(id: id, name: name, coordinate: coordinate, uid: uid)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id,            forKey: .id)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encode(coordinate,    forKey: .coe)
        try container.encode(uid,           forKey: .uid)
    }
    var location: CLLocation {
        return CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
    static func == (lhs: CLLResponse, rhs: CLLResponse) -> Bool {
        // Define equality by identity and position; adjust if you want stricter comparison
        lhs.id == rhs.id && lhs.location == rhs.location
    }
}
