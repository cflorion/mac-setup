#import <Foundation/Foundation.h>

static const NSTimeInterval AppleEpochOffset = 978307200;
static const NSTimeInterval MinimumWakeDelay = 10 * 60;
static const NSTimeInterval MaximumWakeDelay = 36 * 60 * 60;

static void FindWake(id value, NSTimeInterval earliest, NSTimeInterval latest,
                     NSTimeInterval *candidate) {
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dictionary = value;
        NSString *mode = dictionary[@"assertionDetailsModeIdentifier"];
        NSString *reason = dictionary[@"assertionDetailsReason"];
        NSNumber *endDate = dictionary[@"assertionDetailsUserVisibleEndDate"];
        BOOL isSleepReason = [reason isEqualToString:@"schedule"] ||
                             [reason isEqualToString:@"user-action"];
        if ([mode isEqualToString:@"com.apple.sleep.sleep-mode"] && isSleepReason &&
            [endDate isKindOfClass:[NSNumber class]]) {
            NSTimeInterval timestamp = endDate.doubleValue + AppleEpochOffset;
            if (timestamp >= earliest && timestamp <= latest &&
                (*candidate == 0 || timestamp < *candidate)) {
                *candidate = timestamp;
            }
        }
        for (id child in dictionary.allValues) {
            FindWake(child, earliest, latest, candidate);
        }
    } else if ([value isKindOfClass:[NSArray class]]) {
        for (id child in value) {
            FindWake(child, earliest, latest, candidate);
        }
    }
}

int main(void) {
    @autoreleasepool {
        NSString *home = NSHomeDirectory();
        NSString *source = [home stringByAppendingPathComponent:
            @"Library/DoNotDisturb/DB/Assertions.json"];
        NSError *error = nil;
        NSData *sourceData = [NSData dataWithContentsOfFile:source
                                                   options:0
                                                     error:&error];
        if (sourceData == nil) {
            fprintf(stderr,
                    "Somneo Sleep Sync: cannot read Focus schedule: %s. Grant "
                    "Full Disk Access to Somneo Sleep Sync.app.\n",
                    error.localizedDescription.UTF8String);
            return 1;
        }

        id document = [NSJSONSerialization JSONObjectWithData:sourceData
                                                       options:0
                                                         error:&error];
        if (document == nil) {
            fprintf(stderr, "Somneo Sleep Sync: invalid Focus schedule: %s\n",
                    error.localizedDescription.UTF8String);
            return 1;
        }

        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        NSTimeInterval wake = 0;
        FindWake(document, now + MinimumWakeDelay, now + MaximumWakeDelay, &wake);

        NSString *stateDirectory = [home stringByAppendingPathComponent:
            @".local/state/somneo-sleep-sync"];
        if (![[NSFileManager defaultManager] createDirectoryAtPath:stateDirectory
                                       withIntermediateDirectories:YES
                                                        attributes:@{NSFilePosixPermissions: @0700}
                                                             error:&error]) {
            fprintf(stderr, "Somneo Sleep Sync: cannot create state directory: %s\n",
                    error.localizedDescription.UTF8String);
            return 1;
        }

        NSDictionary *output = @{
            @"updated_at": @((long long)now),
            @"wake_at": wake == 0 ? NSNull.null : @((long long)wake),
        };
        NSData *outputData = [NSJSONSerialization dataWithJSONObject:output
                                                              options:0
                                                                error:&error];
        NSString *destination = [stateDirectory stringByAppendingPathComponent:@"wake.json"];
        if (outputData == nil || ![outputData writeToFile:destination
                                                options:NSDataWritingAtomic
                                                  error:&error]) {
            fprintf(stderr, "Somneo Sleep Sync: cannot write wake boundary: %s\n",
                    error.localizedDescription.UTF8String);
            return 1;
        }
        [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0600}
                                         ofItemAtPath:destination
                                                error:nil];
    }
    return 0;
}
