//
//  SADatabaseConnection.h
//  RowPen
//
//  A SQLite database connection.
//
//  This replaces the former SQLite wire-protocol client.  It opens a single
//  local SQLite database file and executes statements through the system
//  libsqlite3.  Results are buffered (see SADatabaseResult.h).
//
//  The Objective-C surface intentionally mirrors the shape the rest of the
//  application already uses, so the controllers keep their current structure
//  while the storage engine underneath becomes SQLite.
//

#import <Foundation/Foundation.h>
#import "SADatabaseResult.h"
#import "SADatabaseGeometryData.h"
#import "SADatabaseDataTypes.h"

@class SADatabaseConnection;

/// Connection state.
typedef NS_ENUM(NSInteger, SADatabaseConnectionState) {
    SADatabaseDisconnected               = 0,
    SADatabaseConnecting                 = 1,
    SADatabaseConnected                  = 2,
    SADatabaseConnectionLostInBackground = 3,
    SADatabaseDisconnecting              = 4
};

/// Answer to a lost-connection question.
typedef NS_ENUM(NSInteger, SADatabaseConnectionLostDecision) {
    SADatabaseConnectionLostDecisionPending = -1,
    SADatabaseConnectionLostDisconnect      = 0,
    SADatabaseConnectionLostReconnect       = 1
};

/// Session status bits.  Only `noBackslashEscapes` is meaningful for SQLite.
typedef struct {
    unsigned int inTransaction:1;
    unsigned int autocommit:1;
    unsigned int _reserved1:1;
    unsigned int moreResultsExists:1;
    unsigned int queryNoGoodIndexUsed:1;
    unsigned int queryNoIndexUsed:1;
    unsigned int cursorExists:1;
    unsigned int lastRowSent:1;
    unsigned int dbDropped:1;
    unsigned int noBackslashEscapes:1;
    unsigned int metadataChanged:1;
    unsigned int queryWasSlow:1;
    unsigned int psOutParams:1;
    unsigned int inTransReadonly:1;
    unsigned int sessionStateChanged:1;
    unsigned int _reserved2:1;
} SADatabaseServerStatusBits;

/// Legacy client capability flags; unused by SQLite.
typedef NS_OPTIONS(NSUInteger, SADatabaseClientFlags) {
    SADatabaseClientFlagCompression = 32,
    SADatabaseClientFlagInteractive = 1024,
    SADatabaseClientFlagMultiResults = (1UL << 17)
};

/// Events the connection reports back to its owner.
@protocol SADatabaseConnectionDelegate <NSObject>
@optional
- (void)willQueryString:(NSString *)query connection:(id)connection;
- (void)queryGaveError:(NSString *)error connection:(id)connection;
- (void)showErrorWithTitle:(NSString *)title message:(NSString *)message;
- (SADatabaseConnectionLostDecision)connectionLost:(id)connection;
@end

/**
 * A connection to one local SQLite database file.
 *
 * All access is serialised through an internal recursive lock, so the
 * connection may be used from background worker threads as the previous
 * SQLite client was.
 */
@interface SADatabaseConnection : NSObject <NSCopying>

#pragma mark - Opening and closing

/// Full path of the SQLite file this connection works with.
@property (readwrite, copy) NSString *filePath;

/// Opens (creating it when `createIfMissing`) the database at `path`.
- (BOOL)openDatabaseAtPath:(NSString *)path createIfMissing:(BOOL)createIfMissing error:(NSError **)error;
- (BOOL)openDatabaseAtPath:(NSString *)path passphrase:(NSData *)passphrase createIfMissing:(BOOL)createIfMissing error:(NSError **)error;
@property (readonly) BOOL encrypted;
- (BOOL)writeUnencryptedCopyToPath:(NSString *)path error:(NSError **)error;

- (BOOL)connect;
- (BOOL)reconnect;
- (void)disconnect;
- (BOOL)isConnected;

/// SQLite connections are always local; these report NO / no path.
- (BOOL)isConnectedViaSSL;
- (BOOL)checkConnection;
- (BOOL)checkConnectionIfNecessary;
- (double)timeConnected;
- (BOOL)userTriggeredDisconnect;
+ (NSString *)findSocketPath;

#pragma mark - Database selection

/// The logical database name exposed to the UI.  For SQLite this is the file
/// name without its extension.
@property (readwrite, copy) NSString *database;
@property (readonly, copy) NSString *databaseDisplayName;

- (BOOL)selectDatabase:(NSString *)aDatabase;
- (BOOL)renameTable:(NSString *)table to:(NSString *)newName inDatabase:(NSString *)schema;

#pragma mark - Metadata helpers

/// Names of the schemas in the file (`main` and any attached databases).
- (NSArray<NSString *> *)databases;
- (NSArray<NSString *> *)databasesLike:(NSString *)nameLikeString;
/// Tables and views in the given schema, sorted by name.
- (NSArray<NSString *> *)tablesFromDatabase:(NSString *)databaseName;
- (NSArray<NSString *> *)tablesLike:(NSString *)nameLikeString fromDatabase:(NSString *)databaseName;
/// Row dictionaries with Name, Type, Rows, Schema and SQL keys.
- (NSArray<NSDictionary *> *)tableStatusFromDatabase:(NSString *)databaseName;
/// Exact row count for the named table in the requested schema.
- (SADatabaseResult *)rowCountForTable:(NSString *)table inDatabase:(NSString *)databaseName;
/// Object name and its stored CREATE statement, in that order.
- (SADatabaseResult *)definitionForObject:(NSString *)object inDatabase:(NSString *)databaseName;
/// Visible columns, including generated columns, with the owning table's strict flag.
- (SADatabaseResult *)columnMetadataForTable:(NSString *)table inDatabase:(NSString *)databaseName;
/// True only for an explicit AUTOINCREMENT primary key, even before the first insert.
- (BOOL)tableHasAutoIncrement:(NSString *)table inDatabase:(NSString *)databaseName;

#pragma mark - Queries

/// Executes native SQL without the legacy SHOW/information_schema translation.
- (NSArray<NSArray *> *)nativeRowsForSQL:(NSString *)sql error:(NSError **)error NS_SWIFT_NAME(rows(forSQL:));
/// Holds the connection and a consistent SQLite read snapshot for the synchronous block.
- (BOOL)withReadSnapshot:(void (^)(void))read error:(NSError **)error NS_SWIFT_NAME(withReadSnapshot(_:));

- (SADatabaseResult *)queryString:(NSString *)theQueryString;
- (SADatabaseResult *)queryString:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName;
- (SADatabaseResult *)queryString:(NSString *)theQueryString assertingDatabaseContext:(NSString *)databaseName;
- (SADatabaseResult *)queryString:(NSString *)theQueryString usingEncoding:(NSStringEncoding)theEncoding withResultType:(SADatabaseResultType)theReturnType;
- (SADatabaseResult *)queryString:(NSString *)theQueryString usingEncoding:(NSStringEncoding)theEncoding withResultType:(SADatabaseResultType)theReturnType assertingDatabase:(NSString *)databaseName;
- (SADatabaseResult *)queryString:(NSString *)theQueryString usingEncoding:(NSStringEncoding)theEncoding withResultType:(SADatabaseResultType)theReturnType assertingDatabaseContext:(NSString *)databaseName;

- (SADatabaseStreamingResult *)streamingQueryString:(NSString *)theQueryString;
- (SADatabaseStreamingResult *)streamingQueryString:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName;
- (id)streamingQueryString:(NSString *)theQueryString useLowMemoryBlockingStreaming:(BOOL)fullStreaming;
- (id)streamingQueryString:(NSString *)theQueryString useLowMemoryBlockingStreaming:(BOOL)fullStreaming assertingDatabase:(NSString *)databaseName;

- (SADatabaseStreamingResultStore *)resultStoreFromQueryString:(NSString *)theQueryString;
- (SADatabaseStreamingResultStore *)resultStoreFromQueryString:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName;
- (SADatabaseStreamingResultStore *)resultStoreFromQueryString:(NSString *)theQueryString assertingDatabaseContext:(NSString *)databaseName;

- (NSArray *)getAllRowsFromQuery:(NSString *)theQueryString;
- (NSArray *)getAllRowsFromQuery:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName;
- (id)getFirstFieldFromQuery:(NSString *)theQueryString;
- (id)getFirstFieldFromQuery:(NSString *)theQueryString assertingDatabase:(NSString *)databaseName;

#pragma mark - Value escaping

- (NSString *)escapeString:(NSString *)theString includingQuotes:(BOOL)includeQuotes;
- (NSString *)escapeAndQuoteString:(NSString *)theString;
- (NSString *)escapeData:(NSData *)theData includingQuotes:(BOOL)includeQuotes;
- (NSString *)escapeAndQuoteData:(NSData *)theData;

#pragma mark - Query state

- (unsigned long long)rowsAffectedByLastQuery;
- (unsigned long long)lastInsertID;
- (BOOL)queryErrored;
- (NSString *)lastErrorMessage;
- (NSUInteger)lastErrorID;
- (NSString *)lastSqlstate;
+ (BOOL)isErrorIDConnectionError:(NSUInteger)theErrorID;
- (void)cancelCurrentQuery;

/// When YES, the last query was interrupted with `-cancelCurrentQuery`.
@property (readwrite, assign) BOOL lastQueryWasCancelled;

#pragma mark - Encoding

/// Text is always UTF-8 in SQLite.
@property (readonly, copy) NSString *encoding;
/// Always succeeds; SQLite stores text as UTF-8.
- (BOOL)setEncoding:(NSString *)encoding;
@property (readwrite, assign) NSStringEncoding stringEncoding;
@property (readwrite, copy) NSString *timeZoneIdentifier;
/// Character set name for a string encoding (always utf8 for SQLite).
+ (NSString *)sqliteCharsetForStringEncoding:(NSStringEncoding)encoding;
/// SQLite has no server-side query threads to kill.
- (BOOL)killQueryOnThreadID:(unsigned long)threadID;
/// Fills the session flags SQLite implies (backslash escapes are off).
- (BOOL)updateServerStatusBits:(SADatabaseServerStatusBits *)statusBits;
@property (readwrite, assign) BOOL encodingUsesLatin1Transport;
- (void)storeEncodingForRestoration;
- (void)restoreStoredEncoding;
- (void)updateTimeZoneIdentifier:(NSString *)timeZoneIdentifier;
- (BOOL)isNotMariadb103;
- (BOOL)isMariaDB;

#pragma mark - Server information

- (NSString *)serverVersionString;
- (NSUInteger)serverMajorVersion;
- (NSUInteger)serverMinorVersion;
- (NSUInteger)serverReleaseVersion;
- (BOOL)serverVersionIsGreaterThanOrEqualTo:(NSUInteger)version;

#pragma mark - Delegate and compatibility properties

@property (readwrite, weak) id<SADatabaseConnectionDelegate> delegate;
@property (readwrite, assign) BOOL delegateQueryLogging;
@property (readwrite, assign) BOOL retryQueriesOnConnectionFailure;
@property (readwrite, assign) unsigned long sqliteConnectionThreadId;
@property (readwrite, assign) BOOL useSSL;
@property (readwrite, copy) NSString *sslKeyFilePath;
@property (readwrite, copy) NSString *sslCertificatePath;
@property (readwrite, copy) NSString *sslCACertificatePath;
@property (readwrite, copy) NSString *sslCipherList;
@property (readwrite, assign) NSUInteger timeout;
@property (readwrite, assign) BOOL useKeepAlive;
@property (readwrite, assign) CGFloat keepAliveInterval;
@property (readwrite, assign) BOOL allowDataLocalInfile;
@property (readwrite, assign) BOOL enableClearTextPlugin;
@property (readwrite, assign) BOOL requestServerPublicKey;
@property (readwrite, assign) SADatabaseClientFlags clientFlags;
- (void)addClientFlags:(SADatabaseClientFlags)opts;
- (void)removeClientFlags:(SADatabaseClientFlags)opts;

#pragma mark - Legacy connection-detail properties

/// Kept so the connection form can be simplified incrementally.  SQLite uses
/// `filePath` only.
@property (readwrite, copy) NSString *host;
@property (readwrite, copy) NSString *username;
@property (readwrite, copy) NSString *password;
@property (readwrite) NSUInteger port;
@property (readwrite) BOOL useSocket;
@property (readwrite, copy) NSString *socketPath;

@end
