//
//  SQLite.swift
//  Explorer
//
//  Created by G. R. Akhtar on 02/11/2025.
//  Copyright © 2025 Home. All rights reserved.
//

import Foundation
import CoreLocation
import SQLite3

enum NetworkError: Error {
    case invalidURL
    case noData
    case encodingFailed
    case decodingFailed

    var localizedDescription: String {
        switch self {
        case .invalidURL: return "The URL is invalid."
        case .noData: return "No data was returned from the server."
        case .encodingFailed: return "Failed to encode the location data."
        case .decodingFailed: return "Failed to decode the server response."
        }
    }
}

final class CSQL {
    private var db: OpaquePointer?

    init?() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.explorer.app"
        let fileName = "\(bundleID).location_buffer.sqlite"
        let path = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName).path

        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            print("❌ SQLite open failed on path: \(path)")
            return nil
        }

        let createTable = """
        CREATE TABLE IF NOT EXISTS locations (
            tid     REAL PRIMARY KEY,
            lat     REAL,
            long    REAL,
            alt     REAL,
            horzAcc REAL,
            vertAcc REAL,
            course  REAL,
            couAcc  REAL,
            speed   REAL,
            spdAcc  REAL
        );
        """
        guard sqlite3_exec(db, createTable, nil, nil, nil) == SQLITE_OK else {
            print("❌ Table creation failed")
            return nil
        }
    }

    func insertBatch(_ locations: [CLLocation]) {
        guard !locations.isEmpty else { return }
        let query = """
            INSERT OR IGNORE INTO locations 
            (tid, lat, long, alt, horzAcc, vertAcc, course, couAcc, speed, spdAcc) 
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        
        sqlite3_exec(db, "BEGIN TRANSACTION", nil, nil, nil)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            print("Prepare failed: \(String(cString: sqlite3_errmsg(db)))")
            return
        }

        for loc in locations {
            sqlite3_bind_double(stmt, 1, loc.timestamp.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 2, loc.coordinate.latitude)
            sqlite3_bind_double(stmt, 3, loc.coordinate.longitude)
            sqlite3_bind_double(stmt, 4, loc.altitude)
            sqlite3_bind_double(stmt, 5, loc.horizontalAccuracy)
            sqlite3_bind_double(stmt, 6, loc.verticalAccuracy)
            sqlite3_bind_double(stmt, 7, loc.course)
            sqlite3_bind_double(stmt, 8, loc.courseAccuracyCompat)
            sqlite3_bind_double(stmt, 9, loc.speed)
            sqlite3_bind_double(stmt,10, loc.speedAccuracy)

            guard sqlite3_step(stmt) == SQLITE_DONE else {
                print("Insert failed: \(String(cString: sqlite3_errmsg(db)))")
                sqlite3_reset(stmt)
                continue
            }
            
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }

        sqlite3_finalize(stmt)
        sqlite3_exec(db, "COMMIT", nil, nil, nil)
    }

    func fetchBatch(limit: Int) -> [CLLocation] {
        let query = """
            SELECT tid, lat, long, alt, horzAcc, vertAcc, course, couAcc, speed, spdAcc
            FROM locations 
            ORDER BY tid ASC 
            LIMIT ?;
        """
        var stmt: OpaquePointer?
        var results = [CLLocation]()

        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            print("Prepare failed: \(String(cString: sqlite3_errmsg(db)))")
            return []
        }
        
        sqlite3_bind_int(stmt, 1, Int32(limit))
        defer { sqlite3_finalize(stmt) } // ensures cleanup even on early return

        while sqlite3_step(stmt) == SQLITE_ROW {
            let tid = sqlite3_column_double(stmt, 0)
            let lat = sqlite3_column_double(stmt, 1)
            let lng = sqlite3_column_double(stmt, 2)
            let alt = sqlite3_column_double(stmt, 3)
            let hra = sqlite3_column_double(stmt, 4)
            let vra = sqlite3_column_double(stmt, 5)
            let cou = sqlite3_column_double(stmt, 6)
            let cua = sqlite3_column_double(stmt, 7)
            let spe = sqlite3_column_double(stmt, 8)
            let spa = sqlite3_column_double(stmt, 9)

            results.append(
                CLLocation.make(
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    altitude:           alt,
                    horizontalAccuracy: hra,
                    verticalAccuracy:   vra,
                    course:             cou,
                    courseAccuracy:     cua,
                    speed:              spe,
                    speedAccuracy:      spa,
                    timestamp: Date(timeIntervalSince1970: TimeInterval(tid))
                )
            )
        }

        return results
    }
    
    func deleteBatch(timestamps: [TimeInterval]) {
        guard !timestamps.isEmpty else { return }
        let placeholders = Array(repeating: "?", count: timestamps.count).joined(separator: ",")
        let query = "DELETE FROM locations WHERE tid IN (\(placeholders));"
        var stmt: OpaquePointer?

        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return }
        for (i, tid) in timestamps.enumerated() {
            sqlite3_bind_double(stmt, Int32(i + 1), tid)
        }

        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    func count() -> Int {
        let query = "SELECT COUNT(*) FROM locations;"
        var stmt: OpaquePointer?
        var result = 0

        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            print("Prepare failed:", String(cString: sqlite3_errmsg(db)))
            return 0
        }
        
        defer { sqlite3_finalize(stmt) } // ensures cleanup even on early return
        let res = sqlite3_step(stmt)
        if  res == SQLITE_ROW {
            result = Int(sqlite3_column_int(stmt, 0))
        }
        else if  res != SQLITE_DONE {
            print("Step failed:", String(cString: sqlite3_errmsg(db)))
        }

        return result
    }

    deinit {
        sqlite3_close(db)
    }
}

final class LocationSyncManager {
    private let sql = CSQL()
    public let batchSize = 10 // OUTAGE
    private var isSyncing = false
    private var locks = [CLLocation]()

    var isOnline: Bool {
        return NetStatus.tell.isConnected
    }
    
    var countLocations: Int {
        return self.sql?.count() ?? 0
    }
    
    func bufferIfOffline(_ locations: [CLLocation]) {
        guard !locations.isEmpty else { return }
        sql?.insertBatch(locations)
    }

    func flushBufferIfOnline(_ eye: UInt, tid: [String: UInt]) {
        guard isOnline, !isSyncing else { return }
        isSyncing = true

        DispatchQueue.global(qos: .background).async { [weak self] in
            guard let self = self else { return }
            
            let rcount = countLocations;
            let lcount = rcount > batchSize ? batchSize : rcount
            let loc = self.sql?.fetchBatch(limit: lcount) ?? []
            guard !loc.isEmpty else {
                self.isSyncing = false
                return
            }

            let set = CLLRelayAndRequest(pid: UInt32(eye), loc: loc, tid: tid)
            self.sendCLLocations(locationData: set) { success in
                if success {
                    let ti = loc.map { $0.timestamp.timeIntervalSince1970 }
                    self.sql?.deleteBatch(timestamps: ti)
                }
                self.isSyncing = false
            }
        }
    }

    func sendCLLocations(locationData: CLLRelayAndRequest, completion: @escaping (Bool) -> Void) {
        dispatchLocationData(locationData) { result in
            switch result {
            case .success:
                completion(true)
            case .failure(let error):
                print("Silent sync error: \(error.localizedDescription)")
                completion(false)
            }
        }
    }

    func dispatchLocationData(_ locationData: CLLRelayAndRequest, completion: @escaping (Result<Data, Error>) -> Void) {
        guard let url = URL(string: urlPath + "/setCLLocationi.php") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }
        
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        do {
            let encoded = try JSONEncoder().encode(locationData)
            request.httpBody = encoded
        } catch {
            completion(.failure(error))
            return
        }
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error = error    { completion(.failure(error)) }
            else if let data = data { completion(.success(data))  }
            else                    { completion(.failure(NetworkError.noData)) }
        }.resume()
    }
}
