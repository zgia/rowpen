//
//  SADatabaseResult.m
//  RowPen
//

#import "SADatabaseResult.h"

static id SADatabaseNullValue(void)
{
    static id nullValue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        nullValue = [NSNull null];
    });
    return nullValue;
}

static id SADatabaseStringValue(id value)
{
    if (!value || value == [NSNull null]) {
        return SADatabaseNullValue();
    }
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSData class]]) {
        NSString *string = [[NSString alloc] initWithData:(NSData *)value encoding:NSUTF8StringEncoding];
        return string ?: [NSString stringWithFormat:@"<data %lu bytes>", (unsigned long)[(NSData *)value length]];
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)value stringValue];
    }
    return [value description];
}

@interface SADatabaseResult () {
    NSArray<NSString *> *_fieldNames;
    NSArray<NSDictionary *> *_fieldDefinitions;
    NSMutableArray<NSArray *> *_rows;
    NSArray *_enumerationRows;
    unsigned long long _currentRowIndex;
    double _queryExecutionTime;
}

- (NSArray *)rowAtIndex:(NSUInteger)index;
- (NSUInteger)rowCount;
- (NSMutableArray<NSArray *> *)mutableRows;
- (NSArray *)allRows;

@end

@implementation SADatabaseResult

@synthesize returnDataAsStrings = _returnDataAsStrings;
@synthesize fieldDefinitions = _fieldDefinitions;
@synthesize defaultRowReturnType = _defaultRowReturnType;

- (instancetype)init
{
    return [self initWithFieldNames:@[] rows:@[]];
}

- (instancetype)initWithFieldNames:(NSArray<NSString *> *)names rows:(NSArray<NSArray *> *)rows
{
    self = [super init];
    if (self) {
        _fieldNames = [names copy] ?: @[];
        _rows = [rows mutableCopy] ?: [NSMutableArray array];
        _currentRowIndex = 0;
        _queryExecutionTime = 0.0;
        // The legacy MySQL client returned dictionary rows by default; many
        // call sites iterate results as NSDictionary, so keep that contract.
        _defaultRowReturnType = SADatabaseResultRowAsDictionary;
        _returnDataAsStrings = NO;

        NSMutableArray<NSDictionary *> *definitions = [NSMutableArray arrayWithCapacity:[_fieldNames count]];
        NSUInteger columnIndex = 0;
        for (NSString *name in _fieldNames) {
            [definitions addObject:@{
                @"name": name,
                @"org_name": name,
                @"table": @"",
                @"org_table": @"",
                @"db": @"",
                @"type": @"",
                @"datacolumnindex": @(columnIndex).stringValue
            }];
            columnIndex++;
        }
        _fieldDefinitions = definitions;
    }
    return self;
}

- (void)setReturnDataAsStrings:(BOOL)returnDataAsStrings
{
    _returnDataAsStrings = returnDataAsStrings;
    _enumerationRows = nil;
}

- (void)setDefaultRowReturnType:(SADatabaseResultRowType)defaultRowReturnType
{
    _defaultRowReturnType = defaultRowReturnType;
    _enumerationRows = nil;
}

- (void)setQueryExecutionTime:(double)time
{
    _queryExecutionTime = time;
}

#pragma mark - Result set information

- (NSUInteger)numberOfFields
{
    return [_fieldNames count];
}

- (unsigned long long)numberOfRows
{
    return (unsigned long long)[self rowCount];
}

- (double)queryExecutionTime
{
    return _queryExecutionTime;
}

- (NSArray<NSString *> *)fieldNames
{
    return _fieldNames;
}

- (NSUInteger)serverMajorVersion
{
    return 3;
}

#pragma mark - Row access

- (NSUInteger)rowCount
{
    return [_rows count];
}

- (NSArray *)rowAtIndex:(NSUInteger)index
{
    if (index >= [_rows count]) {
        return nil;
    }
    return [_rows objectAtIndex:index];
}

- (NSMutableArray<NSArray *> *)mutableRows
{
    return _rows;
}

- (void)seekToRow:(unsigned long long)targetRow
{
    _currentRowIndex = targetRow;
}

- (id)getRow
{
    return [self getRowAsType:_defaultRowReturnType];
}

- (NSArray *)getRowAsArray
{
    return [self getRowAsType:SADatabaseResultRowAsArray];
}

- (NSDictionary *)getRowAsDictionary
{
    return [self getRowAsType:SADatabaseResultRowAsDictionary];
}

- (id)getRowAsType:(SADatabaseResultRowType)theType
{
    if (theType == SADatabaseResultRowAsDefault) {
        theType = _defaultRowReturnType;
    }

    NSArray *row = [self rowAtIndex:(NSUInteger)_currentRowIndex];
    if (!row) {
        return nil;
    }
    _currentRowIndex++;

    NSArray *values = row;
    if (_returnDataAsStrings) {
        NSMutableArray *converted = [NSMutableArray arrayWithCapacity:[row count]];
        for (id value in row) {
            [converted addObject:SADatabaseStringValue(value)];
        }
        values = converted;
    }

    switch (theType) {
        case SADatabaseResultRowAsDictionary: {
            NSMutableDictionary *dictionary = [NSMutableDictionary dictionaryWithCapacity:[values count]];
            NSUInteger count = MIN([values count], [_fieldNames count]);
            for (NSUInteger i = 0; i < count; i++) {
                [dictionary setObject:[values objectAtIndex:i] forKey:[_fieldNames objectAtIndex:i]];
            }
            return dictionary;
        }
        case SADatabaseResultRowAsArray:
        default:
            return values;
    }
}

#pragma mark - Fast enumeration

- (NSArray *)rowsForEnumeration
{
    if (!_returnDataAsStrings && _defaultRowReturnType != SADatabaseResultRowAsDictionary) {
        return _rows;
    }
    if (!_enumerationRows) {
        BOOL asDictionary = (_defaultRowReturnType == SADatabaseResultRowAsDictionary);
        NSMutableArray *convertedRows = [NSMutableArray arrayWithCapacity:[_rows count]];
        for (NSArray *row in _rows) {
            NSArray *values = row;
            if (_returnDataAsStrings) {
                NSMutableArray *converted = [NSMutableArray arrayWithCapacity:[row count]];
                for (id value in row) {
                    [converted addObject:SADatabaseStringValue(value)];
                }
                values = converted;
            }
            if (asDictionary) {
                NSMutableDictionary *dictionary = [NSMutableDictionary dictionaryWithCapacity:[values count]];
                NSUInteger count = MIN([values count], [_fieldNames count]);
                for (NSUInteger i = 0; i < count; i++) {
                    [dictionary setObject:[values objectAtIndex:i] forKey:[_fieldNames objectAtIndex:i]];
                }
                [convertedRows addObject:dictionary];
            } else {
                [convertedRows addObject:values];
            }
        }
        _enumerationRows = convertedRows;
    }
    return _enumerationRows;
}

- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained [])buffer
                                    count:(NSUInteger)len
{
    // The objects must stay alive for the whole iteration.  Converted rows are
    // owned by `_enumerationRows`; the plain rows are owned by `_rows`.
    NSArray *enumerationRows = [self rowsForEnumeration];

    if (state->state >= [enumerationRows count]) {
        return 0;
    }
    if (state->state == 0) {
        state->mutationsPtr = (unsigned long *)(__bridge void *)self;
    }

    NSUInteger count = MIN(len, [enumerationRows count] - state->state);
    [enumerationRows getObjects:buffer range:NSMakeRange((NSUInteger)state->state, count)];
    state->itemsPtr = buffer;
    state->state += count;
    return count;
}

- (void)cancelResultLoad
{
    // Buffered results are complete when handed out.
}

- (NSArray *)getAllRows
{
    return [self allRows];
}

- (NSArray *)allRows
{
    NSMutableArray *allRows = [NSMutableArray arrayWithCapacity:[_rows count]];
    for (NSArray *row in _rows) {
        if (_returnDataAsStrings) {
            NSMutableArray *converted = [NSMutableArray arrayWithCapacity:[row count]];
            for (id value in row) {
                [converted addObject:SADatabaseStringValue(value)];
            }
            [allRows addObject:converted];
        } else {
            [allRows addObject:row];
        }
    }
    return allRows;
}

@end

#pragma mark -

@implementation SADatabaseStreamingResultStore

@synthesize delegate = _delegate;

- (void)replaceExistingResultStore:(SADatabaseStreamingResultStore *)previousResultStore
{
    if (!previousResultStore) {
        return;
    }
    NSMutableArray *rows = [self mutableRows];
    [rows removeAllObjects];
    [rows addObjectsFromArray:[previousResultStore allRows]];
}

- (BOOL)dataDownloaded
{
    return YES;
}

- (void)startDownload
{
    // Rows are already loaded.  Announce completion for asynchronous callers.
    id<SADatabaseStreamingResultStoreDelegate> strongDelegate = _delegate;
    if ([strongDelegate respondsToSelector:@selector(resultStoreDidFinishLoadingData:)]) {
        [strongDelegate resultStoreDidFinishLoadingData:self];
    }
}

- (NSMutableArray *)rowContentsAtIndex:(NSUInteger)rowIndex
{
    NSArray *row = [self rowAtIndex:rowIndex];
    return row ? [row mutableCopy] : [NSMutableArray array];
}

- (id)cellDataAtRow:(NSUInteger)rowIndex column:(NSUInteger)columnIndex
{
    NSArray *row = [self rowAtIndex:rowIndex];
    if (!row || columnIndex >= [row count]) {
        return SADatabaseNullValue();
    }
    return [row objectAtIndex:columnIndex];
}

- (id)cellPreviewAtRow:(NSUInteger)rowIndex column:(NSUInteger)columnIndex previewLength:(NSUInteger)previewLength
{
    id value = [self cellDataAtRow:rowIndex column:columnIndex];
    if (value == [NSNull null]) {
        return value;
    }
    // Callers treat a preview as text (or as data for BLOBs); numeric cells are
    // rendered through their string form.
    if ([value isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)value stringValue];
    }
    if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > previewLength) {
        return [(NSString *)value substringToIndex:previewLength];
    }
    if ([value isKindOfClass:[NSData class]] && [(NSData *)value length] > previewLength) {
        return [(NSData *)value subdataWithRange:NSMakeRange(0, previewLength)];
    }
    return value;
}

- (BOOL)cellIsNullAtRow:(NSUInteger)rowIndex column:(NSUInteger)columnIndex
{
    return [self cellDataAtRow:rowIndex column:columnIndex] == [NSNull null];
}

- (void)addDummyRow
{
    NSMutableArray *dummy = [NSMutableArray array];
    NSUInteger fieldCount = [self numberOfFields];
    for (NSUInteger i = 0; i < fieldCount; i++) {
        [dummy addObject:[NSNull null]];
    }
    [[self mutableRows] addObject:dummy];
}

- (void)insertDummyRowAtIndex:(NSUInteger)anIndex
{
    NSMutableArray *dummy = [NSMutableArray array];
    NSUInteger fieldCount = [self numberOfFields];
    for (NSUInteger i = 0; i < fieldCount; i++) {
        [dummy addObject:[NSNull null]];
    }
    NSMutableArray *rows = [self mutableRows];
    if (anIndex > [rows count]) {
        anIndex = [rows count];
    }
    [rows insertObject:dummy atIndex:anIndex];
}

- (void)removeRowAtIndex:(NSUInteger)anIndex
{
    NSMutableArray *rows = [self mutableRows];
    if (anIndex < [rows count]) {
        [rows removeObjectAtIndex:anIndex];
    }
}

- (void)removeRowsInRange:(NSRange)rangeToRemove
{
    NSMutableArray *rows = [self mutableRows];
    if (rangeToRemove.location >= [rows count]) {
        return;
    }
    NSRange clamped = NSIntersectionRange(rangeToRemove, NSMakeRange(0, [rows count]));
    if (clamped.length > 0) {
        [rows removeObjectsInRange:clamped];
    }
}

- (void)removeAllRows
{
    [[self mutableRows] removeAllObjects];
}

@end

@implementation SADatabaseStreamingResult
@end
