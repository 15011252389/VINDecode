#import "VDHistoryManager.h"
#import "VDVINDecoder.h"
#import <sqlite3.h>

@implementation VDHistoryItem
@end


@interface VDHistoryManager ()
@property (nonatomic, assign) sqlite3 *db;
@property (nonatomic, strong) NSMutableArray<VDHistoryItem *> *cachedHistory;
@end

@implementation VDHistoryManager

+ (instancetype)shared {
    static VDHistoryManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[VDHistoryManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cachedHistory = [NSMutableArray array];
        [self openDatabase];
        [self loadFromDatabase];
    }
    return self;
}

- (void)dealloc {
    if (_db) {
        sqlite3_close(_db);
    }
}

#pragma mark - 数据库

- (NSString *)dbPath {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *documentsDir = [paths firstObject];
    return [documentsDir stringByAppendingPathComponent:@"vin_history.sqlite"];
}

- (void)openDatabase {
    NSString *path = [self dbPath];
    int result = sqlite3_open([path UTF8String], &_db);
    if (result != SQLITE_OK) {
        NSLog(@"VINHistory: Failed to open database at %@", path);
        return;
    }

    const char *sql = "CREATE TABLE IF NOT EXISTS vin_history ("
                      "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                      "vin TEXT NOT NULL UNIQUE, "
                      "summary TEXT, "
                      "source TEXT, "
                      "queried_at REAL NOT NULL)";
    char *errMsg = NULL;
    sqlite3_exec(_db, sql, NULL, NULL, &errMsg);
    if (errMsg) {
        NSLog(@"VINHistory: Create table error: %s", errMsg);
        sqlite3_free(errMsg);
    }
}

- (void)loadFromDatabase {
    [self.cachedHistory removeAllObjects];

    const char *sql = "SELECT vin, summary, source, queried_at FROM vin_history ORDER BY queried_at DESC";
    sqlite3_stmt *stmt;
    int rc = sqlite3_prepare_v2(_db, sql, -1, &stmt, NULL);
    if (rc != SQLITE_OK) return;

    while (sqlite3_step(stmt) == SQLITE_ROW) {
        VDHistoryItem *item = [[VDHistoryItem alloc] init];
        const char *vin_c = (const char *)sqlite3_column_text(stmt, 0);
        item.vin = vin_c ? [NSString stringWithUTF8String:vin_c] : @"";

        const char *summary_c = (const char *)sqlite3_column_text(stmt, 1);
        item.summary = summary_c ? [NSString stringWithUTF8String:summary_c] : nil;

        const char *source_c = (const char *)sqlite3_column_text(stmt, 2);
        item.source = source_c ? [NSString stringWithUTF8String:source_c] : nil;

        double timestamp = sqlite3_column_double(stmt, 3);
        item.queriedAt = [NSDate dateWithTimeIntervalSince1970:timestamp];

        [self.cachedHistory addObject:item];
    }
    sqlite3_finalize(stmt);
}

- (void)saveHistory:(VDVINResult *)result source:(nullable NSString *)source {
    if (!result || !result.vin) return;

    // 如果已存在则更新
    const char *sql = "INSERT OR REPLACE INTO vin_history (vin, summary, source, queried_at) VALUES (?, ?, ?, ?)";
    sqlite3_stmt *stmt;
    int rc = sqlite3_prepare_v2(_db, sql, -1, &stmt, NULL);
    if (rc != SQLITE_OK) return;

    sqlite3_bind_text(stmt, 1, [result.vin UTF8String], -1, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 2, [result.fullDescription UTF8String], -1, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 3, source ? [source UTF8String] : "manual", -1, SQLITE_TRANSIENT);
    sqlite3_bind_double(stmt, 4, result.decodedAt.timeIntervalSince1970);

    sqlite3_step(stmt);
    sqlite3_finalize(stmt);

    // 重新加载
    [self loadFromDatabase];
}

- (NSArray<VDHistoryItem *> *)allHistory {
    return [self.cachedHistory copy];
}

- (NSInteger)historyCount {
    return self.cachedHistory.count;
}

- (void)deleteHistoryAtIndex:(NSInteger)index {
    if (index < 0 || index >= self.cachedHistory.count) return;

    VDHistoryItem *item = self.cachedHistory[index];
    const char *sql = "DELETE FROM vin_history WHERE vin = ?";
    sqlite3_stmt *stmt;
    int rc = sqlite3_prepare_v2(_db, sql, -1, &stmt, NULL);
    if (rc != SQLITE_OK) return;

    sqlite3_bind_text(stmt, 1, [item.vin UTF8String], -1, SQLITE_TRANSIENT);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);

    [self.cachedHistory removeObjectAtIndex:index];
}

- (void)clearAllHistory {
    const char *sql = "DELETE FROM vin_history";
    sqlite3_exec(_db, sql, NULL, NULL, NULL);
    [self.cachedHistory removeAllObjects];
}

- (BOOL)hasHistoryForVIN:(NSString *)vin {
    for (VDHistoryItem *item in self.cachedHistory) {
        if ([item.vin isEqualToString:vin]) return YES;
    }
    return NO;
}

- (nullable VDHistoryItem *)latestHistory {
    return self.cachedHistory.firstObject;
}

@end
