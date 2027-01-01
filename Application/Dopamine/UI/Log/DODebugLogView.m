//
//  DODebugLogView.m
//  Dopamine
//
//  Created by tomt000 on 23/01/2024.
//

#import "DODebugLogView.h"

@implementation DODebugLogView {
    NSMutableString *_pendingLog;
}

-(id)init
{
    if (self = [super init])
    {
        self.textView = [[UITextView alloc] init];
        self.textView.translatesAutoresizingMaskIntoConstraints = NO;
        self.textView.backgroundColor = [UIColor clearColor];
        self.textView.textColor = [UIColor whiteColor];
        self.textView.editable = NO;
        self.textView.scrollEnabled = YES;
        self.textView.textContainerInset = UIEdgeInsetsMake(0, 15, 15, 15);
        self.textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];

        [self addSubview:self.textView];

        [NSLayoutConstraint activateConstraints:@[
            [self.textView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [self.textView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [self.textView.topAnchor constraintEqualToAnchor:self.topAnchor constant:65],
            [self.textView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];        
        
        self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.7];
    }
    return self;
}

-(void)showLog:(NSString *)log
{
    @synchronized (self) {
        if (_pendingLog) {
            [_pendingLog appendFormat:@"> %@\n", log];
            return;
        }
        _pendingLog = [NSMutableString stringWithFormat:@"> %@\n", log];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [self flushLog];
    });
}

-(void)flushLog
{
    NSString *batch;
    @synchronized (self) {
        batch = _pendingLog;
        _pendingLog = nil;
    }

    UITextView *view = self.textView;
    CGFloat bottom = view.contentSize.height + view.adjustedContentInset.bottom;
    BOOL atBottom = view.contentOffset.y + view.bounds.size.height >= bottom - view.font.lineHeight;
    BOOL follow = atBottom && !view.tracking && !view.decelerating && !view.selectedRange.length;
    NSDictionary *attributes = @{NSFontAttributeName: view.font, NSForegroundColorAttributeName: view.textColor};
    [view.textStorage appendAttributedString:[[NSAttributedString alloc] initWithString:batch attributes:attributes]];
    if (follow) {
        [UIView performWithoutAnimation:^{
            [view scrollRangeToVisible:NSMakeRange(view.textStorage.length, 0)];
        }];
    }
}

-(void)didComplete
{

}


@end
