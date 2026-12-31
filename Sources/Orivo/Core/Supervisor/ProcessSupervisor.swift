import Foundation

public final class ProcessSupervisor: @unchecked Sendable {
    public static let shared = ProcessSupervisor()
    
    private var processes: [String: Process] = [:]
    private var exitCodes: [String: Int32] = [:]
    private let queue = DispatchQueue(label: "com.orivo.supervisor", attributes: .concurrent)
    
    private init() {}
    
    public func launch(service: Service, binaryPath: String) throws {
        try queue.sync(flags: .barrier) {
            // Check if already running in supervisor
            if let existing = processes[service.id], existing.isRunning {
                LogManager.shared.log(serviceId: service.id, text: "Service is already running.")
                return
            }
            
            LogManager.shared.log(serviceId: service.id, text: "Launching process from binary: \(binaryPath)")
            
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binaryPath)
            process.arguments = service.arguments
            
            // Set environment
            var env = ProcessInfo.processInfo.environment
            if let serviceEnv = service.environment {
                for (key, val) in serviceEnv {
                    env[key] = val
                }
            }
            process.environment = env
            
            // Set working directory
            if let workDir = service.workingDirectory {
                process.currentDirectoryURL = URL(fileURLWithPath: workDir)
            } else {
                process.currentDirectoryURL = URL(fileURLWithPath: (binaryPath as NSString).deletingLastPathComponent)
            }
            
            // Pipes for standard output and standard error
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe
            
            // Setup asynchronous readability handlers
            let serviceId = service.id
            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                if let output = String(data: data, encoding: .utf8) {
                    LogManager.shared.log(serviceId: serviceId, text: output, isError: false)
                }
            }
            
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                if let output = String(data: data, encoding: .utf8) {
                    LogManager.shared.log(serviceId: serviceId, text: output, isError: true)
                }
            }
            
            // Setup termination handler
            process.terminationHandler = { [weak self] completedProcess in
                // Crucial: Clear readability handlers to prevent leaks and cpu spin
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                
                let exitStatus = completedProcess.terminationStatus
                LogManager.shared.log(serviceId: serviceId, text: "Process exited with code \(exitStatus)")
                
                if let supervisor = self {
                    supervisor.handleProcessExit(process: completedProcess, serviceId: serviceId, exitStatus: exitStatus)
                }
            }
            
            try process.run()
            self.processes[service.id] = process
            self.exitCodes[service.id] = nil
        }
    }
    
    private func handleProcessExit(process: Process, serviceId: String, exitStatus: Int32) {
        queue.async(flags: .barrier) {
            guard self.processes[serviceId] === process else { return }
            self.processes[serviceId] = nil
            self.exitCodes[serviceId] = exitStatus
            
        }
    }

    public func terminateOwned(_ id: String) async -> Bool {
        guard let process = queue.sync(execute: { processes[id] }) else { return true }
        if process.isRunning { process.terminate() }
        for tick in 0..<60 {
            if !process.isRunning { return true }
            if tick == 40 {
                queue.sync {
                    if processes[id] === process && process.isRunning {
                        kill(process.processIdentifier, SIGKILL)
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return !process.isRunning
    }

    public func isAlive(serviceId: String) -> Bool {
        var alive = false
        queue.sync {
            if let process = processes[serviceId] {
                alive = process.isRunning
            }
        }
        return alive
    }
    
    public func hasProcess(serviceId: String) -> Bool {
        var has = false
        queue.sync {
            has = processes[serviceId] != nil
        }
        return has
    }
    
    public func getExitCode(serviceId: String) -> Int32? {
        var code: Int32?
        queue.sync {
            code = exitCodes[serviceId]
        }
        return code
    }
    
    public func killAllSync() {
        queue.sync(flags: .barrier) {
            for (serviceId, process) in processes {
                if process.isRunning {
                    LogManager.shared.log(serviceId: serviceId, text: "Synchronously terminating process.")
                    process.terminate()
                }
            }
            
            // Wait up to 1 second for processes to shut down gracefully
            let start = Date()
            while Date().timeIntervalSince(start) < 1.0 {
                let anyAlive = processes.values.contains { $0.isRunning }
                if !anyAlive { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            
            for (serviceId, process) in processes {
                if process.isRunning {
                    LogManager.shared.log(serviceId: serviceId, text: "Synchronously killing process (SIGKILL).")
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            
            processes.removeAll()
        }
    }
}
