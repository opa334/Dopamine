//
//  DOModalBackAction.m
//  Dopamine
//
//  Created by tomt000 on 24/01/2024.
//

#import "DOModalBackAction.h"

@implementation DOModalBackAction

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (CGRectContainsPoint(self.ignoreFrame, point))
        return NO;
    return [super pointInside:point withEvent:event];
}

- (CGRect)accessibilityFrame {
    CGRect frame = self.bounds;
    frame.size.height = CGRectGetMinY(self.ignoreFrame);
    return UIAccessibilityConvertFrameToScreenCoordinates(frame, self);
}

@end
