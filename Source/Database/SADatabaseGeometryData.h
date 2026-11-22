//
//  SADatabaseGeometryData.h
//  RowPen
//
//  A small binary value wrapper kept for source compatibility with call sites
//  that used to receive SQLite spatial (geometry) values.
//
//  SQLite has no built-in spatial type: columns declared with a geometry
//  affinity are stored as BLOBs, so these values are returned as plain `NSData`
//  and this class is never instantiated by the SQLite data layer.  It remains
//  only so the table/query viewers keep their existing value-formatting paths
//  compiling while they are simplified.
//

#import <Foundation/Foundation.h>

@interface SADatabaseGeometryData : NSObject

/// The raw value bytes.
@property (readonly, copy) NSData *data;

/// A human-readable representation (hex, since SQLite stores spatial values as
/// blobs and does not provide a well-known-text conversion).
@property (readonly, copy) NSString *wktString;

/// Coordinates for the legacy geometry preview view.  SQLite values have no
/// spatial interpretation, so this is always nil.
@property (readonly, copy) NSArray *coordinates;

- (instancetype)initWithData:(NSData *)data;

@end
