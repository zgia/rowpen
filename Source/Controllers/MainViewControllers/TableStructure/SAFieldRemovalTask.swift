import Foundation

@objc enum SAFieldRemovalQueryResult: Int {
    case succeeded
    case cancelled
    case failed
}

/// Immutable field-removal details plus sequencing and cancellation state.
///
/// `SPTableStructure` supplies thin bridges for its legacy query, error, and
/// reload calls; this type owns the cross-thread removal orchestration.
@objc final class SAFieldRemovalTask: NSObject {

    @objc let field: String
    @objc let foreignKeyName: String?
    @objc let table: String
    @objc let database: String

    private static let initialCancellationRetryDelay: TimeInterval = 0.025
    private static let maximumCancellationRetryDelay: TimeInterval = 1

    private let stateLock = NSLock()
    private let cancellationQueue = DispatchQueue(
        label: "net-zgia.rowpen.field-removal-query-cancellation",
        qos: .userInitiated
    )
    private var cancellationRequested = false
    private var queryIsAdmitted = false

    @objc(initWithField:foreignKeyName:table:database:)
    init(field: String, foreignKeyName: String?, table: String, database: String) {
        self.field = field
        self.foreignKeyName = foreignKeyName
        self.table = table
        self.database = database
        super.init()
    }

    @objc func cancel() {
        stateLock.lock()
        cancellationRequested = true
        stateLock.unlock()
    }

    /// Keeps cancellation attempts off the main queue and backs them off while
    /// an admitted query remains active.
    func requestQueryCancellation(_ cancellation: @escaping () -> Void) {
        scheduleCancellationAttempt(
            after: 0,
            nextRetryDelay: Self.initialCancellationRetryDelay,
            cancellation: cancellation
        )
    }

    /// Sequences the optional foreign-key removal and field removal while
    /// keeping legacy controller operations behind focused callbacks.
    @objc(runWithForeignKeyQuery:fieldQuery:foreignKeyFailure:fieldFailure:schemaRefresh:completion:)
    func run(foreignKeyQuery: () -> SAFieldRemovalQueryResult,
             fieldQuery: () -> SAFieldRemovalQueryResult,
             foreignKeyFailure: () -> Void,
             fieldFailure: () -> Void,
             schemaRefresh: () -> Void,
             completion: () -> Void) {
        var previousQueryWasCancelled = false
        var schemaMayHaveChanged = false

        if foreignKeyName != nil,
           let result = runQueryIfAllowed(afterPreviousCancellation: false,
                                          operation: foreignKeyQuery) {
            switch result {
            case .succeeded:
                schemaMayHaveChanged = true
            case .cancelled:
                previousQueryWasCancelled = true
                schemaMayHaveChanged = true
            case .failed:
                foreignKeyFailure()
            }
        }

        if let result = runQueryIfAllowed(
            afterPreviousCancellation: previousQueryWasCancelled,
            operation: fieldQuery
        ) {
            switch result {
            case .succeeded, .cancelled:
                schemaMayHaveChanged = true
            case .failed:
                fieldFailure()
            }
        }

        if schemaMayHaveChanged {
            schemaRefresh()
        }

        if Thread.isMainThread {
            completion()
        } else {
            DispatchQueue.main.sync(execute: completion)
        }
    }

    /// Cancels an admitted query while preventing it from completing its
    /// transition to subsequent connection work. The cancellation closure
    /// must not call back into this task.
    private func cancelAdmittedQuery(_ cancellation: () -> Void) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard cancellationRequested, queryIsAdmitted else {
            return false
        }
        cancellation()
        return true
    }

    private func scheduleCancellationAttempt(
        after delay: TimeInterval,
        nextRetryDelay: TimeInterval,
        cancellation: @escaping () -> Void
    ) {
        cancellationQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, cancelAdmittedQuery(cancellation) else {
                return
            }

            scheduleCancellationAttempt(
                after: nextRetryDelay,
                nextRetryDelay: min(nextRetryDelay * 2, Self.maximumCancellationRetryDelay),
                cancellation: cancellation
            )
        }
    }

    /// Runs a query only while this task remains active and the preceding
    /// query, if any, was not cancelled.
    private func runQueryIfAllowed(
        afterPreviousCancellation queryWasCancelled: Bool,
        operation: () -> SAFieldRemovalQueryResult
    ) -> SAFieldRemovalQueryResult? {
        stateLock.lock()
        guard !queryWasCancelled, !cancellationRequested else {
            stateLock.unlock()
            return nil
        }
        queryIsAdmitted = true
        stateLock.unlock()

        defer {
            stateLock.lock()
            queryIsAdmitted = false
            stateLock.unlock()
        }
        return operation()
    }
}
