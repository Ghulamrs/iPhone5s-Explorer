//
//  MovingAverage.swift
//  Explorer
//
//  Created by G. R. Akhtar on 03/11/2025.
//

class MovingAverage {
    private let windowSize: Int
    private var average: Double = 0.0
    private var count: Int = 0

    init(windowSize: Int) {
        self.windowSize = max(1, windowSize)
    }

    func add(_ newValue: Double) -> Double {
        count = min(count + 1, windowSize)
        let weightOld = Double(count - 1)
        
        average = (average * weightOld + newValue) / Double(count)
        return average
    }

    func currentAverage() -> Double {
        return average
    }
}
