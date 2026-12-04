import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:zachranobed/common/domain/model/carrier_type.dart';
import 'package:zachranobed/common/domain/model/user_data.dart';

/*
 * Command to rebuild the delivery.g.dart file:
 * flutter pub run build_runner build --delete-conflicting-outputs
 */
part 'delivery.freezed.dart';

@freezed
abstract class Delivery with _$Delivery {
  const Delivery._();
  const factory Delivery({
    required String id,
    required String donorId,
    required String recipientId,
    required DeliveryState state,
    required DeliveryType type,
    required Duration confirmationTime,
    required bool hasMeals,
    required bool isPickupConfirmed,
    required Map<String, int> foodBoxes,
  }) = _Delivery;

  /// Whether the pickup confirmation flow applies right now for [user]'s active
  /// pair. Only self-pickup pairs with the feature enabled, in the accepted
  /// state, and before the canteen adds meals. Once meals are added,
  /// confirmation is no longer needed.
  bool isPickupConfirmationActive(UserData user) {
    final pair = user.activePair;
    return pair.carrierId == CarrierType.personal.id &&
        pair.pickupConfirmationEnabled &&
        state == DeliveryState.accepted &&
        !hasMeals;
  }

  /// Whether the delivery ended without any food changing hands, either because
  /// the donor did not donate that day or because the carrier cancelled the
  /// trip. Both cases look the same to the user.
  bool get isUnfulfilled => state == DeliveryState.notUsed || state == DeliveryState.interrupted;

  /// Whether the canteen can confirm this box return right now, taking the
  /// boxes into its stock ahead of the schedule. Only self-delivered returns
  /// that are still on their way and actually carry boxes. This includes the
  /// day the charity sends them, before the scheduled delivery day.
  bool isBoxDeliveryConfirmationActive(UserData user) {
    return user.canConfirmBoxDeliveries &&
        type == DeliveryType.boxDelivery &&
        (state == DeliveryState.accepted ||
            state == DeliveryState.onWayToPickUp ||
            state == DeliveryState.inDelivery) &&
        foodBoxes.isNotEmpty;
  }
}

enum DeliveryState {
  prepared,
  accepted,
  onWayToPickUp,
  inDelivery,
  delivered,
  done,
  notUsed,
  interrupted,
}

enum DeliveryType {
  foodDelivery,
  boxDelivery,
}
