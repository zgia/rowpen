//
//  SADatabaseConnection.m
//  RowPen
//
//  SQLite implementation of the database connection.
//

#import "SADatabaseConnection.h"
#define SQLITE_HAS_CODEC 1
#import "../../Frameworks/SQLCipher/sqlite3.h"
#import <fcntl.h>
#import <unistd.h>
#import <ctype.h>

static NSString *const SADatabaseErrorDomain = @"SADatabaseErrorDomain";

/// Keys used by the synthesised table-status dictionaries, matching the column
/// names the rest of the application reads.
static NSString *const SADatabaseStatusKeyName    = @"Name";
static NSString *const SADatabaseStatusKeyType    = @"Type";
static NSString *const SADatabaseStatusKeyEngine  = @"Engine";
static NSString *const SADatabaseStatusKeyRows    = @"Rows";
static NSString *const SADatabaseStatusKeySchema  = @"Schema";
static NSString *const SADatabaseStatusKeySQL     = @"Create Table";
static NSString *const SADatabaseStatusKeyComment = @"Comment";

@interface SADatabaseConnection () {
    sqlite3 *_db;
    NSData *_openKey;
    NSRecursiveLock *_connectionLock;
    NSUInteger _queryErrorID;
    NSString *_queryErrorMessage;
    NSString *_querySqlstate;
    unsigned long long _affectedRows;
    unsigned long long _insertID;
    double _lastQueryExecutionTime;
    BOOL _userTriggeredDisconnect;
    NSString *_savedEncoding;
    NSStringEncoding _stringEncoding;
    NSString *_encoding;
    BOOL _encodingUsesLatin1Transport;
    double _connectionStartedAt;
}
@end

@implementation SADatabaseConnection

@synthesize delegate = _delegate;
@synthesize filePath = _filePath;
@synthesize database = _database;
@synthesize stringEncoding = _stringEncoding;
@synthesize timeZoneIdentifier = _timeZoneIdentifier;
@synthesize encodingUsesLatin1Transport = _encodingUsesLatin1Transport;
@synthesize lastQueryWasCancelled = _lastQueryWasCancelled;
@synthesize delegateQueryLogging = _delegateQueryLogging;
@synthesize retryQueriesOnConnectionFailure = _retryQueriesOnConnectionFailure;
@synthesize sqliteConnectionThreadId = _sqliteConnectionThreadId;
@synthesize useSSL = _useSSL;
@synthesize sslKeyFilePath = _sslKeyFilePath;
@synthesize sslCertificatePath = _sslCertificatePath;
@synthesize sslCACertificatePath = _sslCACertificatePath;
@synthesize sslCipherList = _sslCipherList;
@synthesize timeout = _timeout;
@synthesize useKeepAlive = _useKeepAlive;
@synthesize keepAliveInterval = _keepAliveInterval;
@synthesize allowDataLocalInfile = _allowDataLocalInfile;
@synthesize enableClearTextPlugin = _enableClearTextPlugin;
@synthesize requestServerPublicKey = _requestServerPublicKey;
@synthesize clientFlags = _clientFlags;
@synthesize host = _host;
@synthesize username = _username;
@synthesize password = _password;
@synthesize port = _port;
@synthesize useSocket = _useSocket;
@synthesize socketPath = _socketPath;

- (instancetype)init
{
    self = [super init];
    if (self) {
        _connectionLock = [[NSRecursiveLock alloc] init];
        _connectionLock.name = @"SADatabaseConnection";
        _queryErrorMessage = nil;
        _stringEncoding = NSUTF8StringEncoding;
        _encoding = @"UTF-8";
        _database = @"main";
        _timeout = 10;
        _keepAliveInterval = 30.0;
        _delegateQueryLogging = YES;
        _lastQueryWasCancelled = NO;
    }
    return self;
}

- (void)dealloc
{
    if (_db) {
        sqlite3_close_v2(_db);
        _db = NULL;
    }
}

#pragma mark - Copying

/**
 * The structure retriever works on a private "cloned" connection so its
 * background queries cannot interleave with the user's.  A SQLite connection is
 * an in-process handle that is already serialised by `_connectionLock`, so the
 * clone is the same connection.
 */
- (id)copyWithZone:(NSZone *)zone
{
    return self;
}

#pragma mark - Opening and closing

- (BOOL)openDatabaseAtPath:(NSString *)path createIfMissing:(BOOL)createIfMissing error:(NSError **)error
{
    return [self openDatabaseAtPath:path passphrase:nil createIfMissing:createIfMissing error:error];
}

- (BOOL)openDatabaseAtPath:(NSString *)path passphrase:(NSData *)passphrase createIfMissing:(BOOL)createIfMissing error:(NSError **)error
{
    [_connectionLock lock];
    @try {
        [self disconnectLocked];
        _openKey = nil;

        if (![path length]) {
            [self _setErrorWithMessage:@"No database file was specified." code:SQLITE_CANTOPEN];
            if (error) {
                *error = [NSError errorWithDomain:SADatabaseErrorDomain
                                             code:SQLITE_CANTOPEN
                                         userInfo:@{NSLocalizedDescriptionKey: @"No database file was specified."}];
            }
            return NO;
        }

        int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX;
        if (createIfMissing) {
            flags |= SQLITE_OPEN_CREATE;
        }

        sqlite3 *handle = NULL;
        int rc = sqlite3_open_v2([path fileSystemRepresentation], &handle, flags, NULL);
        if (rc == SQLITE_OK && passphrase.length) rc = sqlite3_key(handle, passphrase.bytes, (int)passphrase.length);
        if (rc == SQLITE_OK) rc = sqlite3_exec(handle, "SELECT count(*) FROM main.sqlite_schema", NULL, NULL, NULL);
        if (rc != SQLITE_OK) {
            NSString *message = handle ? [NSString stringWithUTF8String:sqlite3_errmsg(handle)] : @"Unable to open the database file.";
            if (handle) sqlite3_close_v2(handle);
            [self _setErrorWithMessage:message code:rc];
            if (error) {
                *error = [NSError errorWithDomain:SADatabaseErrorDomain
                                             code:rc
                                         userInfo:@{NSLocalizedDescriptionKey: message ?: @"Unable to open the database file."}];
            }
            return NO;
        }

        _db = handle;
        _openKey = [passphrase copy];
        sqlite3_busy_timeout(_db, 5000);
        sqlite3_extended_result_codes(_db, 1);
        char *pragmaError = NULL;
        sqlite3_exec(_db, "PRAGMA foreign_keys = ON", NULL, NULL, &pragmaError);
        if (pragmaError) sqlite3_free(pragmaError);

        _filePath = [path copy];
        _database = @"main";
        _queryErrorID = 0;
        _queryErrorMessage = nil;
        _querySqlstate = nil;
        _userTriggeredDisconnect = NO;
        _lastQueryWasCancelled = NO;
        _connectionStartedAt = [NSDate timeIntervalSinceReferenceDate];

        return YES;
    } @finally {
        [_connectionLock unlock];
    }
}

- (BOOL)connect
{
    [_connectionLock lock];
    @try {
        return [self openDatabaseAtPath:_filePath passphrase:_openKey createIfMissing:NO error:NULL];
    } @finally {
        [_connectionLock unlock];
    }
}

- (BOOL)reconnect
{
    return [self connect];
}

- (BOOL)encrypted
{
    [_connectionLock lock];
    BOOL encrypted = _db && _openKey.length;
    [_connectionLock unlock];
    return encrypted;
}

- (BOOL)writeUnencryptedCopyToPath:(NSString *)path error:(NSError **)error
{
    [_connectionLock lock];
    sqlite3 *reader = NULL;
    sqlite3_stmt *statement = NULL;
    char *temporary = NULL;
    BOOL ownsTemporary = NO;
    @try {
        if (!self.encrypted || !sqlite3_get_autocommit(_db)) {
            if (error) *error = [NSError errorWithDomain:SADatabaseErrorDomain code:SQLITE_BUSY userInfo:@{NSLocalizedDescriptionKey:
                NSLocalizedString(@"Open an encrypted database and finish any transaction before saving a copy.", @"SQLCipher export unavailable")}];
            return NO;
        }
        NSString *template = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:@".rowpen-XXXXXX"];
        temporary = strdup(template.fileSystemRepresentation);
        int fd = temporary ? mkstemp(temporary) : -1;
        if (fd < 0) {
            if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
            return NO;
        }
        close(fd);
        ownsTemporary = YES;

        // VACUUM INTO inherits the main connection's codec. An unkeyed
        // in-memory main database produces standard SQLite output.
        int rc = sqlite3_open_v2(":memory:", &reader, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_URI, NULL);
        if (rc == SQLITE_OK) rc = sqlite3_prepare_v2(reader, "ATTACH DATABASE ? AS encrypted KEY ?", -1, &statement, NULL);
        NSString *source = [[[NSURL fileURLWithPath:_filePath] absoluteString] stringByAppendingString:@"?mode=ro"];
        if (rc == SQLITE_OK) rc = sqlite3_bind_text(statement, 1, source.UTF8String, -1, SQLITE_TRANSIENT);
        if (rc == SQLITE_OK) rc = sqlite3_bind_blob(statement, 2, _openKey.bytes, (int)_openKey.length, SQLITE_TRANSIENT);
        if (rc == SQLITE_OK) rc = sqlite3_step(statement);
        sqlite3_finalize(statement);
        statement = NULL;
        if (rc == SQLITE_DONE) rc = sqlite3_prepare_v2(reader, "VACUUM encrypted INTO ?", -1, &statement, NULL);
        if (rc == SQLITE_OK) rc = sqlite3_bind_text(statement, 1, temporary, -1, SQLITE_TRANSIENT);
        if (rc == SQLITE_OK) rc = sqlite3_step(statement);
        if (rc != SQLITE_DONE) {
            if (error) *error = [NSError errorWithDomain:SADatabaseErrorDomain code:rc userInfo:@{NSLocalizedDescriptionKey:
                [NSString stringWithUTF8String:sqlite3_errmsg(reader)]}];
            return NO;
        }
        sqlite3_finalize(statement);
        statement = NULL;
        // Publish only a completed file. Never replace the open database or an existing destination.
        if (link(temporary, path.fileSystemRepresentation) != 0) {
            if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
            return NO;
        }
        return YES;
    } @finally {
        sqlite3_finalize(statement);
        sqlite3_close_v2(reader);
        if (ownsTemporary) unlink(temporary);
        free(temporary);
        [_connectionLock unlock];
    }
}

- (void)disconnect
{
    [_connectionLock lock];
    @try {
        [self disconnectLocked];
        _userTriggeredDisconnect = YES;
        _openKey = nil;
    } @finally {
        [_connectionLock unlock];
    }
}

- (void)disconnectLocked
{
    if (_db) {
        sqlite3_interrupt(_db);
        sqlite3_close_v2(_db);
        _db = NULL;
    }
}

- (BOOL)isConnected
{
    return _db != NULL;
}

- (BOOL)isConnectedViaSSL
{
    return NO;
}

- (BOOL)checkConnection
{
    return [self isConnected];
}

- (BOOL)checkConnectionIfNecessary
{
    return [self isConnected];
}

- (double)timeConnected
{
    if (!_db) {
        return 0.0;
    }
    return [NSDate timeIntervalSinceReferenceDate] - _connectionStartedAt;
}

- (BOOL)userTriggeredDisconnect
{
    return _userTriggeredDisconnect;
}

+ (NSString *)findSocketPath
{
    return nil;
}

#pragma mark - Database selection

- (NSString *)databaseDisplayName
{
    return _database ?: @"main";
}

- (BOOL)selectDatabase:(NSString *)aDatabase
{
    // A SQLite file holds one primary schema; switching between the schemas it
    // contains is a matter of qualification, not of a server-side USE.
    if (![aDatabase length]) {
        return NO;
    }
    _database = [aDatabase copy];
    return YES;
}

#pragma mark - Metadata helpers

- (BOOL)renameTable:(NSString *)table to:(NSString *)newName inDatabase:(NSString *)schema
{
    [_connectionLock lock];
    @try {
        NSString *database = [self quotedIdentifierForSchema:schema];
        BOOL (^rename)(NSString *, NSString *) = ^BOOL(NSString *source, NSString *target) {
            [self queryString:[NSString stringWithFormat:@"ALTER TABLE %@.%@ RENAME TO %@", database,
                               [self quotedIdentifierForSchema:source], [self quotedIdentifierForSchema:target]]];
            return !self.queryErrored;
        };
        if ([table isEqualToString:newName]) return YES;
        if ([table caseInsensitiveCompare:newName] != NSOrderedSame) return rename(table, newName);

        // SQLite needs an intermediate name for a case-only rename.
        [self queryString:@"SAVEPOINT sa_rename"];
        if (self.queryErrored) return NO;
        NSString *temporaryName = NSUUID.UUID.UUIDString;
        if (rename(table, temporaryName) && rename(temporaryName, newName)) {
            [self queryString:@"RELEASE sa_rename"];
            if (!self.queryErrored) return YES;
        }
        NSString *message = self.lastErrorMessage;
        int code = (int)self.lastErrorID;
        [self queryString:@"ROLLBACK TO sa_rename"];
        [self queryString:@"RELEASE sa_rename"];
        [self _setErrorWithMessage:message code:code];
        return NO;
    } @finally {
        [_connectionLock unlock];
    }
}

- (NSArray<NSString *> *)schemaNames
{
    NSMutableArray<NSString *> *schemas = [NSMutableArray array];
    SADatabaseResult *result = [self queryString:@"PRAGMA database_list"];
    [result setDefaultRowReturnType:SADatabaseResultRowAsArray];
    for (NSArray *row in result) {
        if ([row count] > 1 && [row objectAtIndex:1] != [NSNull null]) {
            [schemas addObject:[row objectAtIndex:1]];
        }
    }
    if (![schemas count]) {
        [schemas addObject:@"main"];
    }
    return schemas;
}

- (NSArray<NSString *> *)databases
{
    NSArray *schemas = [self schemaNames];
    return [schemas count] ? schemas : @[ @"main" ];
}

- (NSArray<NSString *> *)databasesLike:(NSString *)nameLikeString
{
    NSArray *schemas = [self databases];
    if (![nameLikeString length]) {
        return schemas;
    }
    NSString *pattern = [nameLikeString stringByReplacingOccurrencesOfString:@"%" withString:@".*"];
    pattern = [pattern stringByReplacingOccurrencesOfString:@"_" withString:@"."];
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"SELF MATCHES[c] %@", [NSString stringWithFormat:@"^%@$", pattern]];
    return [schemas filteredArrayUsingPredicate:predicate];
}

- (NSString *)quotedIdentifierForSchema:(NSString *)schema
{
    return [NSString stringWithFormat:@"\"%@\"", [(schema ?: @"main") stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]];
}

- (NSArray<NSString *> *)tablesFromDatabase:(NSString *)databaseName
{
    NSString *schema = [databaseName length] ? databaseName : @"main";
    NSString *query = [NSString stringWithFormat:
                       @"SELECT name FROM %@.sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite\\_%%' ESCAPE '\\' ORDER BY name",
                       [self quotedIdentifierForSchema:schema]];
    SADatabaseResult *result = [self queryString:query];
    NSMutableArray *tables = [NSMutableArray array];
    [result setDefaultRowReturnType:SADatabaseResultRowAsArray];
    for (NSArray *row in result) {
        if ([row count] > 0 && [row objectAtIndex:0] != [NSNull null]) {
            [tables addObject:[row objectAtIndex:0]];
        }
    }
    return tables;
}

- (NSArray<NSString *> *)tablesLike:(NSString *)nameLikeString fromDatabase:(NSString *)databaseName
{
    NSArray *tables = [self tablesFromDatabase:databaseName];
    if (![nameLikeString length]) {
        return tables;
    }
    NSString *pattern = [nameLikeString stringByReplacingOccurrencesOfString:@"%" withString:@".*"];
    pattern = [pattern stringByReplacingOccurrencesOfString:@"_" withString:@"."];
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"SELF MATCHES[c] %@", [NSString stringWithFormat:@"^%@$", pattern]];
    return [tables filteredArrayUsingPredicate:predicate];
}

- (NSArray<NSDictionary *> *)tableStatusFromDatabase:(NSString *)databaseName
{
    NSString *schema = [databaseName length] ? databaseName : @"main";
    NSString *query = [NSString stringWithFormat:
                       @"SELECT name, type, sql FROM %@.sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite\\_%%' ESCAPE '\\' ORDER BY name",
                       [self quotedIdentifierForSchema:schema]];
    SADatabaseResult *result = [self queryString:query];
    NSMutableArray *statuses = [NSMutableArray array];
    [result setDefaultRowReturnType:SADatabaseResultRowAsArray];
    for (NSArray *row in result) {
        if ([row count] < 3) continue;
        NSString *name = [row objectAtIndex:0];
        NSString *type = [row objectAtIndex:1];
        id sql = [row objectAtIndex:2];
        unsigned long long rowCount = 0;
        if ([type isEqualToString:@"table"]) {
            id countValue = [self getFirstFieldFromQuery:[NSString stringWithFormat:
                                                          @"SELECT COUNT(*) FROM %@.%@",
                                                          [self quotedIdentifierForSchema:schema],
                                                          [self quotedIdentifierForSchema:name]]];
            if ([countValue respondsToSelector:@selector(unsignedLongLongValue)]) {
                rowCount = [countValue unsignedLongLongValue];
            }
        }
        [statuses addObject:@{
            SADatabaseStatusKeyName: name,
            SADatabaseStatusKeyType: type,
            SADatabaseStatusKeyEngine: @"SQLite",
            SADatabaseStatusKeyRows: @(rowCount),
            SADatabaseStatusKeySchema: schema,
            SADatabaseStatusKeySQL: (sql && sql != [NSNull null]) ? sql : @"",
            SADatabaseStatusKeyComment: @""
        }];
    }
    return statuses;
}

#pragma mark - Queries

- (NSArray<NSArray *> *)nativeRowsForSQL:(NSString *)sql error:(NSError **)error
{
    [_connectionLock lock];
    @try {
        [self _clearError];
        if (!_db) [self _setErrorWithMessage:@"The database is not open." code:SQLITE_MISUSE];
        SADatabaseResult *result = _db ? [self _executeSQL:sql resultType:SADatabaseResultAsResult] : nil;
        if (!result && error) {
            *error = [NSError errorWithDomain:SADatabaseErrorDomain code:_queryErrorID
                                     userInfo:@{NSLocalizedDescriptionKey: _queryErrorMessage}];
        }
        return result.allRows;
    } @finally {
        [_connectionLock unlock];
    }
}

- (BOOL)withReadSnapshot:(void (^)(void))read error:(NSError **)error
{
    [_connectionLock lock];
    @try {
        if (![self nativeRowsForSQL:@"SAVEPOINT rowpen_dump" error:error]) return NO;
        @try {
            read();
        } @finally {
            if (![self nativeRowsForSQL:@"RELEASE rowpen_dump" error:error]) return NO;
        }
        return YES;
    } @finally {
        [_connectionLock unlock];
    }
}

- (SADatabaseResult *)queryString:(NSString *)theQueryString
{
    return [self queryString:theQueryString usingEncoding:NSUTF8StringEncoding withResultType:SADatabaseResultAsResult];
}

- (SADatabaseResult *)queryString:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName
{
    return [self queryString:theQueryString usingEncoding:NSUTF8StringEncoding withResultType:SADatabaseResultAsResult assertingDatabase:databaseName];
}

- (SADatabaseResult *)queryString:(NSString *)theQueryString assertingDatabaseContext:(NSString *)databaseName
{
    return [self queryString:theQueryString assertingDatabase:databaseName];
}

- (SADatabaseResult *)queryString:(NSString *)theQueryString usingEncoding:(NSStringEncoding)theEncoding withResultType:(SADatabaseResultType)theReturnType
{
    return [self queryString:theQueryString usingEncoding:theEncoding withResultType:theReturnType assertingDatabase:nil];
}

- (SADatabaseResult *)queryString:(NSString *)theQueryString usingEncoding:(NSStringEncoding)theEncoding withResultType:(SADatabaseResultType)theReturnType assertingDatabase:(NSString *)databaseName
{
    return [self queryString:theQueryString usingEncoding:theEncoding withResultType:theReturnType assertingDatabaseContext:databaseName];
}

- (SADatabaseResult *)queryString:(NSString *)theQueryString usingEncoding:(NSStringEncoding)theEncoding withResultType:(SADatabaseResultType)theReturnType assertingDatabaseContext:(NSString *)databaseName
{
    if (![theQueryString length]) {
        return nil;
    }

    [_connectionLock lock];
    @try {
        [self _clearError];
        _lastQueryWasCancelled = NO;
        _affectedRows = 0;
        _insertID = 0;

        if (!_db) {
            [self _setErrorWithMessage:@"The database is not open." code:SQLITE_MISUSE];
            return nil;
        }

        // Metadata statements are translated to their SQLite equivalents.  The
        // controllers are being migrated to the native metadata helpers, but
        // this keeps scripts and older call sites working.
        SADatabaseResult *translated = [self _translatedMetadataQuery:theQueryString];
        if (translated) {
            return translated;
        }

        NSDate *start = [NSDate date];
        SADatabaseResult *result = [self _executeSQL:theQueryString resultType:theReturnType];
        _lastQueryExecutionTime = -[start timeIntervalSinceNow];
        [result setQueryExecutionTime:_lastQueryExecutionTime];
        return result;
    } @finally {
        [_connectionLock unlock];
    }
}

- (SADatabaseStreamingResult *)streamingQueryString:(NSString *)theQueryString
{
    return [self streamingQueryString:theQueryString useLowMemoryBlockingStreaming:NO];
}

- (SADatabaseStreamingResult *)streamingQueryString:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName
{
    return [self streamingQueryString:theQueryString useLowMemoryBlockingStreaming:NO assertingDatabase:databaseName];
}

- (id)streamingQueryString:(NSString *)theQueryString useLowMemoryBlockingStreaming:(BOOL)fullStreaming
{
    return [self streamingQueryString:theQueryString useLowMemoryBlockingStreaming:fullStreaming assertingDatabase:nil];
}

- (id)streamingQueryString:(NSString *)theQueryString useLowMemoryBlockingStreaming:(BOOL)fullStreaming assertingDatabase:(NSString *)databaseName
{
    SADatabaseResult *result = [self queryString:theQueryString
                                  usingEncoding:NSUTF8StringEncoding
                                 withResultType:SADatabaseResultAsFastStreamingResult
                             assertingDatabase:databaseName];
    if (!result) {
        return nil;
    }
    return [[SADatabaseStreamingResult alloc] initWithFieldNames:[result fieldNames] rows:[result allRows]];
}

- (SADatabaseStreamingResultStore *)resultStoreFromQueryString:(NSString *)theQueryString
{
    return [self resultStoreFromQueryString:theQueryString assertingDatabase:nil];
}

- (SADatabaseStreamingResultStore *)resultStoreFromQueryString:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName
{
    return [self resultStoreFromQueryString:theQueryString assertingDatabaseContext:databaseName];
}

- (SADatabaseStreamingResultStore *)resultStoreFromQueryString:(NSString *)theQueryString assertingDatabaseContext:(NSString *)databaseName
{
    SADatabaseResult *result = [self queryString:theQueryString
                                  usingEncoding:NSUTF8StringEncoding
                                 withResultType:SADatabaseResultAsResult
                             assertingDatabase:databaseName];
    if (!result) {
        return nil;
    }
    SADatabaseStreamingResultStore *store = [[SADatabaseStreamingResultStore alloc] initWithFieldNames:[result fieldNames] rows:[result allRows]];
    [store setQueryExecutionTime:[result queryExecutionTime]];
    return store;
}

- (NSArray *)getAllRowsFromQuery:(NSString *)theQueryString
{
    return [self getAllRowsFromQuery:theQueryString assertingDatabase:nil];
}

- (NSArray *)getAllRowsFromQuery:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName
{
    SADatabaseResult *result = [self queryString:theQueryString assertingDatabase:databaseName];
    NSMutableArray *rows = [NSMutableArray array];
    [result setDefaultRowReturnType:SADatabaseResultRowAsArray];
    for (NSArray *row in result) {
        [rows addObject:row];
    }
    return rows;
}

- (id)getFirstFieldFromQuery:(NSString *)theQueryString
{
    return [self getFirstFieldFromQuery:theQueryString assertingDatabase:nil];
}

- (id)getFirstFieldFromQuery:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName
{
    SADatabaseResult *result = [self queryString:theQueryString assertingDatabase:databaseName];
    NSArray *row = [result getRowAsArray];
    if (!row || ![row count]) {
        return nil;
    }
    return [row objectAtIndex:0];
}

- (SADatabaseResult *)_executeSQL:(NSString *)sql resultType:(SADatabaseResultType)resultType
{
    const char *statementBytes = [sql UTF8String];
    const char *cursor = statementBytes;
    NSArray *fieldNames = @[];
    NSMutableArray *rows = [NSMutableArray array];
    BOOL executedAnyStatement = NO;

    if (_delegateQueryLogging && [_delegate respondsToSelector:@selector(willQueryString:connection:)]) {
        [_delegate willQueryString:sql connection:self];
    }

    while (cursor && *cursor) {
        // Skip whitespace and empty statements.
        while (*cursor && (isspace((unsigned char)*cursor) || *cursor == ';')) {
            cursor++;
        }
        if (!*cursor) {
            break;
        }

        sqlite3_stmt *statement = NULL;
        const char *nextStatement = NULL;
        int rc = sqlite3_prepare_v2(_db, cursor, -1, &statement, &nextStatement);
        if (rc != SQLITE_OK) {
            [self _setErrorWithMessage:[NSString stringWithUTF8String:sqlite3_errmsg(_db)] code:rc];
            [self _reportErrorToDelegate];
            return nil;
        }
        if (!statement) {
            cursor = nextStatement;
            continue;
        }

        executedAnyStatement = YES;

        int columnCount = sqlite3_column_count(statement);
        if (columnCount > 0 && [rows count] > 0) {
            // A later statement produced a result set; drop the earlier rows.
            [rows removeAllObjects];
        }
        if (columnCount > 0) {
            NSMutableArray *names = [NSMutableArray arrayWithCapacity:(NSUInteger)columnCount];
            for (int i = 0; i < columnCount; i++) {
                const char *name = sqlite3_column_name(statement, i);
                [names addObject:name ? [NSString stringWithUTF8String:name] : [NSString stringWithFormat:@"column%d", i]];
            }
            fieldNames = names;

            while ((rc = sqlite3_step(statement)) == SQLITE_ROW) {
                NSMutableArray *row = [NSMutableArray arrayWithCapacity:(NSUInteger)columnCount];
                for (int i = 0; i < columnCount; i++) {
                    [row addObject:[self _valueForStatement:statement column:i]];
                }
                [rows addObject:row];
            }
        } else {
            rc = sqlite3_step(statement);
            fieldNames = @[];
            [rows removeAllObjects];
        }

        if (rc == SQLITE_INTERRUPT) {
            _lastQueryWasCancelled = YES;
            [self _setErrorWithMessage:@"Query cancelled." code:rc];
            sqlite3_finalize(statement);
            [self _reportErrorToDelegate];
            return nil;
        }
        if (rc != SQLITE_DONE && rc != SQLITE_OK) {
            [self _setErrorWithMessage:[NSString stringWithUTF8String:sqlite3_errmsg(_db)] code:rc];
            sqlite3_finalize(statement);
            [self _reportErrorToDelegate];
            return nil;
        }

        sqlite3_finalize(statement);
        cursor = nextStatement;
    }

    if (!executedAnyStatement) {
        return [[SADatabaseResult alloc] initWithFieldNames:@[] rows:@[]];
    }

    _affectedRows = (unsigned long long)sqlite3_changes(_db);
    _insertID = (unsigned long long)sqlite3_last_insert_rowid(_db);

    if (resultType == SADatabaseResultAsStreamingResultStore) {
        return [[SADatabaseStreamingResultStore alloc] initWithFieldNames:fieldNames rows:rows];
    }
    if (resultType == SADatabaseResultAsFastStreamingResult || resultType == SADatabaseResultAsLowMemStreamingResult) {
        return [[SADatabaseStreamingResult alloc] initWithFieldNames:fieldNames rows:rows];
    }
    return [[SADatabaseResult alloc] initWithFieldNames:fieldNames rows:rows];
}

- (id)_valueForStatement:(sqlite3_stmt *)statement column:(int)column
{
    int type = sqlite3_column_type(statement, column);
    switch (type) {
        case SQLITE_INTEGER:
            return @(sqlite3_column_int64(statement, column));
        case SQLITE_FLOAT:
            return @(sqlite3_column_double(statement, column));
        case SQLITE_TEXT: {
            const void *bytes = sqlite3_column_text(statement, column);
            int length = sqlite3_column_bytes(statement, column);
            if (!bytes) {
                return [NSNull null];
            }
            NSString *string = [[NSString alloc] initWithBytes:bytes length:(NSUInteger)length encoding:NSUTF8StringEncoding];
            if (!string) {
                string = [[NSString alloc] initWithBytes:bytes length:(NSUInteger)length encoding:NSISOLatin1StringEncoding];
            }
            return string ?: [NSNull null];
        }
        case SQLITE_BLOB: {
            const void *bytes = sqlite3_column_blob(statement, column);
            int length = sqlite3_column_bytes(statement, column);
            if (!bytes) {
                return [NSNull null];
            }
            return [NSData dataWithBytes:bytes length:(NSUInteger)length];
        }
        case SQLITE_NULL:
        default:
            return [NSNull null];
    }
}

#pragma mark - SQLite-compatible metadata translation

/**
 * Translates the handful of SQLite metadata statements that remain in the
 * application (and in user SQL) into SQLite equivalents.  Returns nil when the
 * statement needs no translation.
 */
- (SADatabaseResult *)_translatedMetadataQuery:(NSString *)query
{
    NSString *trimmed = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([trimmed hasSuffix:@";"]) {
        trimmed = [[trimmed substringToIndex:[trimmed length] - 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    NSString *uppercased = [trimmed uppercaseString];

    // SQLite's information_schema has no SQLite equivalent.  Queries against it
    // are answered with an empty result set so callers fall back to their
    // "feature unavailable" paths instead of surfacing a "no such table" error.
    if ([uppercased rangeOfString:@"INFORMATION_SCHEMA"].location != NSNotFound) {
        return [[SADatabaseResult alloc] initWithFieldNames:@[] rows:@[]];
    }

    // Statements that have no meaning in SQLite.
    if ([uppercased hasPrefix:@"SET "] || [uppercased hasPrefix:@"USE "] ||
        [uppercased hasPrefix:@"LOCK TABLES"] || [uppercased hasPrefix:@"UNLOCK TABLES"] ||
        [uppercased hasPrefix:@"START TRANSACTION"] || [uppercased hasPrefix:@"FLUSH "]) {
        return [[SADatabaseResult alloc] initWithFieldNames:@[] rows:@[]];
    }

    // SHOW DATABASES
    if ([uppercased hasPrefix:@"SHOW DATABASES"] || [uppercased hasPrefix:@"SHOW SCHEMAS"]) {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *schema in [self databases]) {
            [rows addObject:@[ schema ]];
        }
        return [[SADatabaseResult alloc] initWithFieldNames:@[ @"Database" ] rows:rows];
    }

    // SHOW [FULL] TABLES [FROM db] [LIKE 'pattern']
    if ([uppercased hasPrefix:@"SHOW FULL TABLES"] || [uppercased hasPrefix:@"SHOW TABLES"]) {
        BOOL full = [uppercased hasPrefix:@"SHOW FULL TABLES"];
        NSString *schema = [self _databaseNameFromShowStatement:trimmed];
        NSString *tableQuery = [NSString stringWithFormat:
                                @"SELECT name, type FROM %@.sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite\\_%%' ESCAPE '\\' ORDER BY name",
                                [self quotedIdentifierForSchema:schema]];
        SADatabaseResult *raw = [self _executeSQL:tableQuery resultType:SADatabaseResultAsResult];
        NSMutableArray *rows = [NSMutableArray array];
        [raw setDefaultRowReturnType:SADatabaseResultRowAsArray];
        for (NSArray *row in raw) {
            NSString *type = [row objectAtIndex:1];
            [rows addObject:@[ [row objectAtIndex:0], [type isEqualToString:@"view"] ? @"VIEW" : @"BASE TABLE" ]];
        }
        NSArray *names = full ? @[ @"Tables_in_main", @"Table_type" ] : @[ @"Tables_in_main" ];
        return [[SADatabaseResult alloc] initWithFieldNames:names rows:rows];
    }

    // SHOW TABLE STATUS [FROM db] [LIKE 'pattern']
    if ([uppercased hasPrefix:@"SHOW TABLE STATUS"]) {
        NSString *schema = [self _databaseNameFromShowStatement:trimmed];
        NSArray *statuses = [self tableStatusFromDatabase:schema];
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *status in statuses) {
            [rows addObject:@[
                status[SADatabaseStatusKeyName],
                status[SADatabaseStatusKeyEngine],
                status[SADatabaseStatusKeyRows],
                @"",
                status[SADatabaseStatusKeyRows],
                @"0",
                @"0",
                @"0",
                @"0",
                @"0",
                @"0",
                @"",
                @"",
                @"",
                @"",
                status[SADatabaseStatusKeyComment]
            ]];
        }
        NSArray *names = @[ @"Name", @"Engine", @"Version", @"Row_format", @"Rows", @"Avg_row_length",
                            @"Data_length", @"Max_data_length", @"Index_length", @"Data_free",
                            @"Auto_increment", @"Create_time", @"Update_time", @"Check_time",
                            @"Collation", @"Comment" ];
        return [[SADatabaseResult alloc] initWithFieldNames:names rows:rows];
    }

    // SHOW COLUMNS FROM table
    if ([uppercased hasPrefix:@"SHOW COLUMNS"] || [uppercased hasPrefix:@"SHOW FULL COLUMNS"]) {
        NSString *table = [self _tableNameFromShowStatement:trimmed];
        return [self _columnListResultForTable:table];
    }

    // SHOW CREATE TABLE/VIEW/TRIGGER name
    if ([uppercased hasPrefix:@"SHOW CREATE "]) {
        NSString *table = [self _tableNameFromShowStatement:trimmed];
        return [self definitionForObject:table inDatabase:_database];
    }

    // SHOW INDEX FROM table
    if ([uppercased hasPrefix:@"SHOW INDEX"] || [uppercased hasPrefix:@"SHOW KEYS"]) {
        NSString *table = [self _tableNameFromShowStatement:trimmed];
        return [self _indexListResultForTable:table];
    }

    // SHOW TRIGGERS [FROM db]
    if ([uppercased hasPrefix:@"SHOW TRIGGERS"]) {
        return [self _triggerListResult];
    }

    // SHOW WARNINGS / ERRORS return empty sets.
    if ([uppercased hasPrefix:@"SHOW WARNINGS"] || [uppercased hasPrefix:@"SHOW ERRORS"] ||
        [uppercased hasPrefix:@"SHOW VARIABLES"] || [uppercased hasPrefix:@"SHOW STATUS"] ||
        [uppercased hasPrefix:@"SHOW ENGINES"] || [uppercased hasPrefix:@"SHOW COLLATION"] ||
        [uppercased hasPrefix:@"SHOW CHARACTER SET"] || [uppercased hasPrefix:@"SHOW PROCESSLIST"]) {
        return [[SADatabaseResult alloc] initWithFieldNames:@[] rows:@[]];
    }

    return nil;
}

- (NSString *)_databaseNameFromShowStatement:(NSString *)statement
{
    NSRange fromRange = [statement rangeOfString:@" FROM " options:NSCaseInsensitiveSearch];
    if (fromRange.location == NSNotFound) {
        fromRange = [statement rangeOfString:@" IN " options:NSCaseInsensitiveSearch];
    }
    if (fromRange.location == NSNotFound) {
        return _database ?: @"main";
    }
    NSString *remainder = [statement substringFromIndex:NSMaxRange(fromRange)];
    NSMutableString *identifier = [NSMutableString string];
    for (NSUInteger i = 0; i < [remainder length]; i++) {
        unichar c = [remainder characterAtIndex:i];
        if (c == '`' || c == '"') {
            continue;
        }
        if ([[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:c]) {
            if ([identifier length]) break;
            continue;
        }
        if (c == ';') break;
        [identifier appendFormat:@"%C", c];
    }
    return [identifier length] ? identifier : (_database ?: @"main");
}

- (NSString *)_tableNameFromShowStatement:(NSString *)statement
{
    NSArray *tokens = [statement componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *cleanTokens = [NSMutableArray array];
    for (NSString *token in tokens) {
        if ([token length]) [cleanTokens addObject:token];
    }
    if ([cleanTokens count] < 3) {
        return nil;
    }
    // SHOW COLUMNS FROM `t` / SHOW CREATE TABLE `t` / SHOW INDEX FROM `t`
    NSString *candidate = [cleanTokens lastObject];
    if ([candidate hasPrefix:@"FROM"] || [candidate isEqualToString:@"IN"]) {
        return nil;
    }
    candidate = [candidate stringByReplacingOccurrencesOfString:@"`" withString:@""];
    candidate = [candidate stringByReplacingOccurrencesOfString:@"\"" withString:@""];
    NSRange dot = [candidate rangeOfString:@"." options:NSBackwardsSearch];
    if (dot.location != NSNotFound) {
        candidate = [candidate substringFromIndex:NSMaxRange(dot)];
    }
    return candidate;
}

- (SADatabaseResult *)_columnListResultForTable:(NSString *)table
{
    if (![table length]) {
        return [[SADatabaseResult alloc] initWithFieldNames:@[] rows:@[]];
    }
    NSString *pragma = [NSString stringWithFormat:@"PRAGMA %@.table_info(\"%@\")",
                        [self quotedIdentifierForSchema:_database ?: @"main"],
                        [table stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]];
    SADatabaseResult *raw = [self _executeSQL:pragma resultType:SADatabaseResultAsResult];
    NSMutableArray *rows = [NSMutableArray array];
    [raw setDefaultRowReturnType:SADatabaseResultRowAsArray];
    for (NSArray *row in raw) {
        if ([row count] < 6) continue;
        NSString *name = [row objectAtIndex:1];
        NSString *type = [row objectAtIndex:2];
        NSNumber *notNull = [row objectAtIndex:3];
        id defaultValue = [row objectAtIndex:4];
        NSNumber *primaryKey = [row objectAtIndex:5];
        [rows addObject:@[
            name,
            [type length] ? type : @"",
            [notNull boolValue] ? @"NO" : @"YES",
            [primaryKey boolValue] ? @"PRI" : @"",
            (defaultValue && defaultValue != [NSNull null]) ? defaultValue : [NSNull null],
            @""
        ]];
    }
    return [[SADatabaseResult alloc] initWithFieldNames:@[ @"Field", @"Type", @"Null", @"Key", @"Default", @"Extra" ] rows:rows];
}

- (SADatabaseResult *)rowCountForTable:(NSString *)table inDatabase:(NSString *)databaseName
{
    return [self queryString:[NSString stringWithFormat:@"SELECT COUNT(*) AS \"Rows\" FROM %@.%@",
                              [self quotedIdentifierForSchema:databaseName ?: _database],
                              [self quotedIdentifierForSchema:table]]];
}

- (SADatabaseResult *)columnMetadataForTable:(NSString *)table inDatabase:(NSString *)databaseName
{
    NSString *schema = [self escapeAndQuoteString:databaseName ?: _database ?: @"main"];
    NSString *name = [self escapeAndQuoteString:table];
    NSString *sql = [NSString stringWithFormat:
        @"SELECT x.cid, x.name, x.type, x.\"notnull\", x.dflt_value, x.pk, x.hidden, t.strict, "
         "(t.wr = 0 AND x.pk = 1 AND upper(x.type) = 'INTEGER' AND NOT EXISTS "
         "(SELECT 1 FROM pragma_index_list(t.name, t.schema) WHERE origin = 'pk')) AS rowid_alias "
         "FROM pragma_table_list AS t JOIN pragma_table_xinfo(t.name, t.schema) AS x "
         "WHERE t.schema = %@ COLLATE NOCASE AND t.name = %@ COLLATE NOCASE AND x.hidden <> 1 ORDER BY x.cid", schema, name];
    return [self queryString:sql];
}

- (BOOL)tableHasAutoIncrement:(NSString *)table inDatabase:(NSString *)databaseName
{
    [_connectionLock lock];
    @try {
        NSString *schema = databaseName ?: _database ?: @"main";
        // Use the actual primary key name since a user column can shadow rowid.
        NSString *column = [self getFirstFieldFromQuery:[NSString stringWithFormat:
            @"SELECT name FROM pragma_table_info(%@, %@) WHERE pk = 1",
            [self escapeAndQuoteString:table], [self escapeAndQuoteString:schema]]];
        if (!column) return NO;

        int autoIncrement = 0;
        int rc = sqlite3_table_column_metadata(_db, schema.UTF8String, table.UTF8String, column.UTF8String,
                                               NULL, NULL, NULL, NULL, &autoIncrement);
        if (rc != SQLITE_OK) {
            [self _setErrorWithMessage:[NSString stringWithUTF8String:sqlite3_errmsg(_db)] code:rc];
            return NO;
        }
        return autoIncrement != 0;
    } @finally {
        [_connectionLock unlock];
    }
}

- (SADatabaseResult *)definitionForObject:(NSString *)object inDatabase:(NSString *)databaseName
{
    return [self queryString:[NSString stringWithFormat:
                              @"SELECT name AS \"Table\", sql AS \"Create Table\" FROM %@.sqlite_master "
                              @"WHERE type IN ('table','view') AND name = %@ COLLATE NOCASE",
                              [self quotedIdentifierForSchema:databaseName ?: _database],
                              [self escapeAndQuoteString:object]]];
}

- (SADatabaseResult *)_indexListResultForTable:(NSString *)table
{
    if (![table length]) {
        return [[SADatabaseResult alloc] initWithFieldNames:@[] rows:@[]];
    }
    NSString *quotedTable = [table stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
    NSMutableArray *rows = [NSMutableArray array];
    NSString *schema = [self quotedIdentifierForSchema:_database];
    SADatabaseResult *indexes = [self _executeSQL:[NSString stringWithFormat:@"PRAGMA %@.index_list(\"%@\")", schema, quotedTable]
                                       resultType:SADatabaseResultAsResult];
    [indexes setDefaultRowReturnType:SADatabaseResultRowAsArray];
    for (NSArray *index in indexes) {
        if ([index count] < 2) continue;
        NSString *indexName = [index objectAtIndex:1];
        BOOL unique = [index count] > 2 ? [[index objectAtIndex:2] boolValue] : NO;
        SADatabaseResult *columns = [self _executeSQL:[NSString stringWithFormat:@"PRAGMA %@.index_info(\"%@\")", schema,
                                                       [indexName stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]]
                                           resultType:SADatabaseResultAsResult];
        [columns setDefaultRowReturnType:SADatabaseResultRowAsArray];
        for (NSArray *column in columns) {
            if ([column count] < 3) continue;
            [rows addObject:@[
                table, @(unique ? 0 : 1), indexName, @([[column objectAtIndex:0] integerValue] + 1),
                [column objectAtIndex:2]
            ]];
        }
    }
    return [[SADatabaseResult alloc] initWithFieldNames:@[ @"Table", @"Non_unique", @"Key_name", @"Seq_in_index", @"Column_name" ] rows:rows];
}

- (SADatabaseResult *)_triggerListResult
{
    NSString *query = [NSString stringWithFormat:
                       @"SELECT name, tbl_name, sql FROM %@.sqlite_master WHERE type = 'trigger' ORDER BY name",
                       [self quotedIdentifierForSchema:_database ?: @"main"]];
    SADatabaseResult *raw = [self _executeSQL:query resultType:SADatabaseResultAsResult];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray *row in raw) {
    [raw setDefaultRowReturnType:SADatabaseResultRowAsArray];
        if ([row count] < 3) continue;
        [rows addObject:@[ [row objectAtIndex:0], @"AFTER", @"", [row objectAtIndex:1], @"", [row objectAtIndex:2] ]];
    }
    return [[SADatabaseResult alloc] initWithFieldNames:@[ @"Trigger", @"Event", @"Table", @"Statement", @"Timing", @"sql_mode" ] rows:rows];
}

#pragma mark - Value escaping

- (NSString *)escapeString:(NSString *)theString includingQuotes:(BOOL)includeQuotes
{
    if (!theString) {
        return nil;
    }
    // Cell values can be numbers or blobs even though the API takes a string;
    // normalise rather than crashing on a non-string message.
    id value = (id)theString;
    if (![value isKindOfClass:[NSString class]]) {
        if ([value isKindOfClass:[NSNumber class]]) {
            value = [(NSNumber *)value stringValue];
        } else if ([value isKindOfClass:[NSData class]]) {
            value = [[NSString alloc] initWithData:(NSData *)value encoding:NSUTF8StringEncoding] ?: @"";
        } else {
            value = [value description];
        }
    }
    NSString *escaped = [(NSString *)value stringByReplacingOccurrencesOfString:@"'" withString:@"''"];
    if (includeQuotes) {
        return [NSString stringWithFormat:@"'%@'", escaped];
    }
    return escaped;
}

- (NSString *)escapeAndQuoteString:(NSString *)theString
{
    return [self escapeString:theString includingQuotes:YES];
}

- (NSString *)escapeData:(NSData *)theData includingQuotes:(BOOL)includeQuotes
{
    if (!theData) {
        return nil;
    }
    NSData *data = (NSData *)theData;
    if (![data isKindOfClass:[NSData class]]) {
        if ([data isKindOfClass:[NSString class]]) {
            data = [(NSString *)data dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
        } else if ([data isKindOfClass:[NSNumber class]]) {
            data = [[(NSNumber *)data stringValue] dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
        } else {
            data = [NSData data];
        }
    }
    NSMutableString *hex = [NSMutableString stringWithCapacity:([data length] * 2) + 3];
    [hex appendString:@"X'"];
    const unsigned char *bytes = [data bytes];
    for (NSUInteger i = 0; i < [data length]; i++) {
        [hex appendFormat:@"%02X", bytes[i]];
    }
    [hex appendString:@"'"];
    return hex;
}

- (NSString *)escapeAndQuoteData:(NSData *)theData
{
    return [self escapeData:theData includingQuotes:YES];
}

#pragma mark - Query state

- (unsigned long long)rowsAffectedByLastQuery
{
    return _affectedRows;
}

- (unsigned long long)lastInsertID
{
    return _insertID;
}

- (BOOL)queryErrored
{
    return _queryErrorID != 0;
}

- (NSString *)lastErrorMessage
{
    return _queryErrorMessage;
}

- (NSUInteger)lastErrorID
{
    return _queryErrorID;
}

- (NSString *)lastSqlstate
{
    return _querySqlstate;
}

+ (BOOL)isErrorIDConnectionError:(NSUInteger)theErrorID
{
    return theErrorID == SQLITE_CANTOPEN || theErrorID == SQLITE_NOTADB || theErrorID == SQLITE_CORRUPT;
}

- (void)cancelCurrentQuery
{
    if (_db) {
        _lastQueryWasCancelled = YES;
        sqlite3_interrupt(_db);
    }
}

#pragma mark - Encoding

- (NSString *)encoding
{
    return _encoding;
}

- (BOOL)setEncoding:(NSString *)encoding
{
    if (encoding) {
        _encoding = [encoding copy];
    }
    return YES;
}

+ (NSString *)sqliteCharsetForStringEncoding:(NSStringEncoding)encoding
{
    return @"utf8";
}

- (BOOL)killQueryOnThreadID:(unsigned long)threadID
{
    return NO;
}

- (BOOL)updateServerStatusBits:(SADatabaseServerStatusBits *)statusBits
{
    if (statusBits) {
        // SQLite string literals do not use backslash escapes; a backslash is an
        // ordinary character.  Keeping the parser's flag in step matters for the
        // multi-statement SQL importer.
        statusBits->noBackslashEscapes = 1;
        statusBits->autocommit = 1;
    }
    return YES;
}

- (void)storeEncodingForRestoration
{
    _savedEncoding = [_encoding copy];
}

- (void)restoreStoredEncoding
{
    if (_savedEncoding) {
        _encoding = _savedEncoding;
        _savedEncoding = nil;
    }
}

- (void)updateTimeZoneIdentifier:(NSString *)timeZoneIdentifier
{
    _timeZoneIdentifier = [timeZoneIdentifier copy];
}

- (BOOL)isNotMariadb103
{
    return YES;
}

- (BOOL)isMariaDB
{
    return NO;
}

#pragma mark - Server information

- (NSString *)serverVersionString
{
    return [NSString stringWithUTF8String:sqlite3_libversion()] ?: @"3.0.0";
}

- (NSUInteger)serverMajorVersion
{
    return 3;
}

- (NSUInteger)serverMinorVersion
{
    NSArray *components = [[self serverVersionString] componentsSeparatedByString:@"."];
    if ([components count] > 1) {
        return (NSUInteger)[[components objectAtIndex:1] integerValue];
    }
    return 0;
}

- (NSUInteger)serverReleaseVersion
{
    NSArray *components = [[self serverVersionString] componentsSeparatedByString:@"."];
    if ([components count] > 2) {
        return (NSUInteger)[[components objectAtIndex:2] integerValue];
    }
    return 0;
}

- (BOOL)serverVersionIsGreaterThanOrEqualTo:(NSUInteger)version
{
    // SQLite always satisfies the legacy SQLite feature gates used by the UI.
    return YES;
}

#pragma mark - Client flags

- (void)addClientFlags:(SADatabaseClientFlags)opts
{
    _clientFlags |= opts;
}

- (void)removeClientFlags:(SADatabaseClientFlags)opts
{
    _clientFlags &= ~opts;
}

#pragma mark - Errors

- (void)_clearError
{
    _queryErrorID = 0;
    _queryErrorMessage = nil;
    _querySqlstate = nil;
}

- (void)_setErrorWithMessage:(NSString *)message code:(NSUInteger)code
{
    _queryErrorID = code;
    _queryErrorMessage = [message copy] ?: @"Unknown database error.";
    _querySqlstate = nil;
}

- (void)_reportErrorToDelegate
{
    if ([_delegate respondsToSelector:@selector(queryGaveError:connection:)]) {
        [_delegate queryGaveError:_queryErrorMessage connection:self];
    }
}

@end
