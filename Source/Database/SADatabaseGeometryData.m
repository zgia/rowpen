//
//  SADatabaseGeometryData.m
//  RowPen
//

#import "SADatabaseGeometryData.h"

@interface SADatabaseGeometryData ()
@property (readwrite, copy) NSData *data;
@end

@implementation SADatabaseGeometryData

- (instancetype)initWithData:(NSData *)data
{
    self = [super init];
    if (self) {
        _data = [data copy] ?: [NSData data];
    }
    return self;
}

- (NSArray *)coordinates
{
    return nil;
}

- (NSString *)wktString
{
    const unsigned char *bytes = [self.data bytes];
    NSMutableString *hex = [NSMutableString stringWithCapacity:[self.data length] * 2];
    for (NSUInteger i = 0; i < [self.data length]; i++) {
        [hex appendFormat:@"%02X", bytes[i]];
    }
    return hex;
}

@end
