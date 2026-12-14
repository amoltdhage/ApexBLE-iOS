import Foundation
import SwiftData

/// Configures the SwiftData container for persisted peripherals, characteristic history, and telemetry sessions.
public enum SwiftDataContainer {
    public static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema([
            PeripheralEntity.self,
            CharacteristicValueHistory.self,
            SessionLog.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory
        )
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Fallback to in-memory store if persistent store migration fails
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("Unable to initialize SwiftData ModelContainer: \(error)")
            }
        }
    }
}
