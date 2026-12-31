// MSL transform for the shadow early-out (see fm27_render.m, HSM)
static NSString *const kHeader = @"fragment Mtl_FragmentOut xlatMtlMain(";
static NSString *const kDecl = @"    texture2d<float, access::sample > _FMShadowMinMax [[ texture(64) ]] ,\n";
static NSString *const kSampler = @"constexpr sampler fm_mm_sampler(filter::nearest, mip_filter::none, address::clamp_to_edge);\n";

static NSInteger matchBrace(NSString *s, NSInteger i) {
    NSInteger depth = 0, n = s.length;
    for (NSInteger j = i; j < n; j++) {
        unichar c = [s characterAtIndex:j];
        if (c == '{') depth++;
        else if (c == '}' && --depth == 0) return j;
    }
    return -1;
}

static NSString *patchMSL(NSString *text, int *count) {
    *count = 0;
    if (![text containsString:@"_AdditionalLightsShadowmapTexture.sample_compare"] || ![text containsString:kHeader]) return nil;
    static NSRegularExpression *anchor, *elseRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        anchor = [NSRegularExpression regularExpressionWithPattern:@"([ \\t]*)(u_xlatb\\d+(?:\\.[xyzw])?) = 0\\.0<LightShadows\\._AdditionalShadowParams\\[int\\((u_xlatu\\d+(?:\\.[xyzw])?)\\)\\]\\.y;\\n" options:0 error:nil];
        elseRe = [NSRegularExpression regularExpressionWithPattern:@"^\\s*else\\s*\\{\\s*(u_xlat\\d+(?:\\.[xyzw])?) = _AdditionalLightsShadowmapTexture\\.sample_compare\\(sampler_LinearClampCompare, (u_xlat\\d+)\\.xy, saturate\\(\\2\\.z\\), level\\(0\\.0\\)\\);" options:0 error:nil];
    });
    NSMutableArray<NSArray *> *edits = [NSMutableArray array]; // [pos, insert]
    for (NSTextCheckingResult *m in [anchor matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSString *b = [text substringWithRange:[m rangeAtIndex:2]];
        NSString *ifPat = [NSString stringWithFormat:@"^[ \\t]*if\\(%@\\)\\{", [NSRegularExpression escapedPatternForString:b]];
        NSRegularExpression *ifRe = [NSRegularExpression regularExpressionWithPattern:ifPat options:NSRegularExpressionAnchorsMatchLines error:nil];
        NSUInteger after = NSMaxRange(m.range);
        NSTextCheckingResult *im = [ifRe firstMatchInString:text options:NSMatchingAnchored range:NSMakeRange(after, text.length - after)];
        if (!im) continue;
        NSInteger ob = [text rangeOfString:@"{" options:0 range:NSMakeRange(im.range.location, text.length - im.range.location)].location;
        NSInteger cb = matchBrace(text, ob);
        if (cb < 0) continue;
        NSTextCheckingResult *em = [elseRe firstMatchInString:text options:NSMatchingAnchored range:NSMakeRange(cb + 1, text.length - cb - 1)];
        if (!em) continue;
        NSString *var = [text substringWithRange:[em rangeAtIndex:1]], *c = [text substringWithRange:[em rangeAtIndex:2]];
        NSString *head = [NSString stringWithFormat:@" float2 fm_mm = _FMShadowMinMax.sample(fm_mm_sampler, %@.xy, level(0.0)).xy; float fm_z = saturate(%@.z); if (fm_z >= fm_mm.y) { %@ = 1.0; } else if (fm_z < fm_mm.x) { %@ = 0.0; } else {", c, c, var, var];
        // innermost {...} blocks inside the shadow block that contain a sample_compare = the filter bodies
        NSMutableArray<NSArray *> *stack = [NSMutableArray array];
        for (NSInteger i = ob + 1; i < cb; i++) {
            unichar ch = [text characterAtIndex:i];
            if (ch == '{') [stack addObject:@[@(i), @NO]];
            else if (ch == '}' && stack.count) {
                NSArray *top = stack.lastObject; [stack removeLastObject];
                if (stack.count) stack[stack.count - 1] = @[stack.lastObject[0], @YES];
                NSInteger o = [top[0] integerValue];
                if (![top[1] boolValue] && [[text substringWithRange:NSMakeRange(o, i - o)] containsString:@"_AdditionalLightsShadowmapTexture.sample_compare"]) {
                    [edits addObject:@[@(o + 1), head]]; [edits addObject:@[@(i), @" }"]];
                    (*count)++;
                }
            }
        }
    }
    if (*count == 0) return nil;
    [edits sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [b[0] compare:a[0]]; }];
    NSMutableString *out = [text mutableCopy];
    for (NSArray *e in edits) [out insertString:e[1] atIndex:[e[0] unsignedIntegerValue]];
    NSRange h = [out rangeOfString:kHeader];
    [out replaceCharactersInRange:h withString:[NSString stringWithFormat:@"%@%@\n%@", kSampler, kHeader, kDecl]];
    return out;
}

