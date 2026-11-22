//
//  SADatabaseResult.h
//  RowPen
//
//  A buffered SQLite result set.
//
//  SQLite is an in-process database, so every result is read into memory while
//  the statement is stepped.  The buffered model keeps the rest of the
//  application (which was written against a streaming SQLite client) unchanged
//  while removing the need for a background row-download thread.
//

#import <Foundation/Foundation.h>

/// How rows are returned by the default `-getRow` accessor and by fast enumeration.
typedef NS_ENUM(NSInteger, SADatabaseResultRowType) {
    SADatabaseResultRowAsDefault    = 0,
    SADatabaseResultRowAsArray      = 1,
    SADatabaseResultRowAsDictionary = 2
};

/// The kind of object a query should return.
typedef NS_ENUM(NSInteger, SADatabaseResultType) {
    SADatabaseResultAsResult                = 0,
    SADatabaseResultAsFastStreamingResult   = 1,
    SADatabaseResultAsLowMemStreamingResult = 2,
    SADatabaseResultAsStreamingResultStore  = 3
};

/// Value processor hints, kept for source compatibility with call sites that
/// describe how a column should be interpreted.
typedef NS_ENUM(NSInteger, SADatabaseResultFieldProcessor) {
    SADatabaseResultFieldAsUnhandled    = 0,
    SADatabaseResultFieldAsString       = 1,
    SADatabaseResultFieldAsStringOrBlob = 2,
    SADatabaseResultFieldAsBlob         = 3,
    SADatabaseResultFieldAsBit          = 4,
    SADatabaseResultFieldAsGeometry     = 5,
    SADatabaseResultFieldAsNull         = 6
};

@class SADatabaseResult, SADatabaseStreamingResultStore;

/// Delegate used by the result store to announce that its rows are available.
@protocol SADatabaseStreamingResultStoreDelegate <NSObject>
@optional
- (void)resultStoreDidFinishLoadingData:(SADatabaseStreamingResultStore *)resultStore;
@end

/**
 * An immutable, fully buffered result set.
 *
 * NULL cells are represented by `NSNull`, integers by `NSNumber`, floating
 * point values by `NSNumber`, text by `NSString` and blobs by `NSData`.
 */
@interface SADatabaseResult : NSObject <NSFastEnumeration>

/// Builds a result from already-materialised rows.  Used by the connection and
/// by the metadata helpers that synthesise small result sets.
- (instancetype)initWithFieldNames:(NSArray<NSString *> *)names
                              rows:(NSArray<NSArray *> *)rows;

- (NSUInteger)numberOfFields;
- (unsigned long long)numberOfRows;
- (double)queryExecutionTime;
- (void)setQueryExecutionTime:(double)time;
- (NSArray<NSString *> *)fieldNames;

/// A snapshot of every buffered row, honouring `returnDataAsStrings`.
- (NSArray *)allRows;

/// Alias kept for call sites written against the former client.
- (NSArray *)getAllRows;

/// Per-column definition dictionaries, mirroring the keys the table content
/// editor reads (`name`, `org_name`, `org_table`, `db`, `type`).
@property (readwrite, copy) NSArray<NSDictionary *> *fieldDefinitions;

- (void)seekToRow:(unsigned long long)targetRow;
- (id)getRow;
- (NSArray *)getRowAsArray;
- (NSDictionary *)getRowAsDictionary;
- (id)getRowAsType:(SADatabaseResultRowType)theType;

/// Cancellation is a no-op for buffered results; reads are already complete.
- (void)cancelResultLoad;

/// Interpret textual/blob cells as strings when returning rows.
@property (readwrite, assign, nonatomic) BOOL returnDataAsStrings;

/// The row type used by `-getRow` and by fast enumeration.
@property (readwrite, assign) SADatabaseResultRowType defaultRowReturnType;

/// SQLite has no server version; kept so version checks degrade gracefully.
@property (readonly, assign) NSUInteger serverMajorVersion;

@end

/**
 * The result store used by the table content and custom query views.
 *
 * It is a buffered result whose rows can also be edited in place (dummy rows
 * while inserting, removal after a delete) and which exposes row/column level
 * accessors to avoid building intermediate arrays in tight loops.
 */
@interface SADatabaseStreamingResultStore : SADatabaseResult

@property (readwrite, unsafe_unretained) id<SADatabaseStreamingResultStoreDelegate> delegate;

/// Whether the buffered rows have finished loading (always YES).
- (BOOL)dataDownloaded;

- (void)replaceExistingResultStore:(SADatabaseStreamingResultStore *)previousResultStore;
- (void)startDownload;

- (NSMutableArray *)rowContentsAtIndex:(NSUInteger)rowIndex;
- (id)cellDataAtRow:(NSUInteger)rowIndex column:(NSUInteger)columnIndex;
- (id)cellPreviewAtRow:(NSUInteger)rowIndex column:(NSUInteger)columnIndex previewLength:(NSUInteger)previewLength;
- (BOOL)cellIsNullAtRow:(NSUInteger)rowIndex column:(NSUInteger)columnIndex;

- (void)addDummyRow;
- (void)insertDummyRowAtIndex:(NSUInteger)anIndex;
- (void)removeRowAtIndex:(NSUInteger)anIndex;
- (void)removeRowsInRange:(NSRange)rangeToRemove;
- (void)removeAllRows;

@end

/**
 * A streaming-shaped result.  SQLite results are materialised eagerly, so this
 * is a distinct type only so existing call sites can keep asking for one.
 */
@interface SADatabaseStreamingResult : SADatabaseResult
@end

/// Fast row-count accessor used in the table content view's tight loops.
static inline unsigned long long SADatabaseResultStoreGetRowCount(SADatabaseStreamingResultStore *store)
{
    typedef unsigned long long (*SADatabaseResultStoreRowCountMethodPtr)(SADatabaseStreamingResultStore *, SEL);
    static SADatabaseResultStoreRowCountMethodPtr cachedMethodPointer;
    static SEL cachedSelector;
    if (!cachedSelector) cachedSelector = @selector(numberOfRows);
    if (!cachedMethodPointer) cachedMethodPointer = (SADatabaseResultStoreRowCountMethodPtr)[store methodForSelector:cachedSelector];
    return cachedMethodPointer(store, cachedSelector);
}

/// Fast preview accessor used in the table content view's tight loops.
static inline id SADatabaseResultStorePreviewAtRowAndColumn(SADatabaseStreamingResultStore *store, NSUInteger rowIndex, NSUInteger columnIndex, NSUInteger previewLength)
{
    typedef id (*SADatabaseResultStorePreviewMethodPtr)(SADatabaseStreamingResultStore *, SEL, NSUInteger, NSUInteger, NSUInteger);
    static SADatabaseResultStorePreviewMethodPtr cachedMethodPointer;
    static SEL cachedSelector;
    if (!cachedSelector) cachedSelector = @selector(cellPreviewAtRow:column:previewLength:);
    if (!cachedMethodPointer) cachedMethodPointer = (SADatabaseResultStorePreviewMethodPtr)[store methodForSelector:cachedSelector];
    return cachedMethodPointer(store, cachedSelector, rowIndex, columnIndex, previewLength);
}

/// Fast cell accessor used in the table content view's tight loops.
static inline id SADatabaseResultStoreObjectAtRowAndColumn(SADatabaseStreamingResultStore *store, NSUInteger rowIndex, NSUInteger columnIndex)
{
    typedef id (*SADatabaseResultStoreObjectMethodPtr)(SADatabaseStreamingResultStore *, SEL, NSUInteger, NSUInteger);
    static SADatabaseResultStoreObjectMethodPtr cachedMethodPointer;
    static SEL cachedSelector;
    if (!cachedSelector) cachedSelector = @selector(cellDataAtRow:column:);
    if (!cachedMethodPointer) cachedMethodPointer = (SADatabaseResultStoreObjectMethodPtr)[store methodForSelector:cachedSelector];
    return cachedMethodPointer(store, cachedSelector, rowIndex, columnIndex);
}

/// Fast row accessor used in the table content view's tight loops.
static inline NSMutableArray *SADatabaseResultStoreGetRow(SADatabaseStreamingResultStore *store, NSUInteger rowIndex)
{
    typedef NSMutableArray *(*SADatabaseResultStoreGetRowMethodPtr)(SADatabaseStreamingResultStore *, SEL, NSUInteger);
    static SADatabaseResultStoreGetRowMethodPtr cachedMethodPointer;
    static SEL cachedSelector;
    if (!cachedSelector) cachedSelector = @selector(rowContentsAtIndex:);
    if (!cachedMethodPointer) cachedMethodPointer = (SADatabaseResultStoreGetRowMethodPtr)[store methodForSelector:cachedSelector];
    return cachedMethodPointer(store, cachedSelector, rowIndex);
}
