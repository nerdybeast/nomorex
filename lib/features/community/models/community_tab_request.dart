import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';

/// Community's two tabs, in tab bar order.
enum CommunityTab { programs, workouts }

/// Asks Community to show [tab]. Passed as the route's `extra`, and compared
/// by identity: each request is a new object, so asking for the same tab again
/// still switches back to it after the lifter has moved. Never make it const.
class CommunityTabRequest {
  CommunityTabRequest(this.tab);

  final CommunityTab tab;
}

void openCommunity(BuildContext context, CommunityTab tab) =>
    context.go(AppConstants.routeCommunity, extra: CommunityTabRequest(tab));
