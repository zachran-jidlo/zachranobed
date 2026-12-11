import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';
import 'package:zachranobed/common/data/dto/delivery_dto.dart';
import 'package:zachranobed/common/data/dto/delivery_pickup_confirmation_dto.dart';
import 'package:zachranobed/common/data/dto/food_box_delivery_dto.dart';
import 'package:zachranobed/common/data/dto/meal_dto.dart';
import 'package:zachranobed/common/data/utils/firestore_utils.dart';
import 'package:zachranobed/common/domain/model/delivery_page_cursor.dart';
import 'package:zachranobed/common/domain/utils/date_time_utils.dart';
import 'package:zachranobed/common/domain/utils/future_utils.dart';

class DeliveryService {
  /// Valid states for delivery items in history.
  final List<String> _validHistoryStates = [
    DeliveryStateDto.accepted.toJson(),
    DeliveryStateDto.onWayToPickUp.toJson(),
    DeliveryStateDto.inDelivery.toJson(),
    DeliveryStateDto.delivered.toJson(),
    DeliveryStateDto.done.toJson(),
  ];

  final _collection = FirebaseFirestore.instance
      .collection('deliveries')
      .withConverter(
        fromFirestore: (snapshot, options) {
          final json = snapshot.data() ?? {};
          json['id'] = snapshot.id;
          return DeliveryDto.fromJson(json);
        },
        toFirestore: (value, options) {
          final json = value.toJson();
          json.remove('id');
          return json;
        },
      );

  /// Observes a delivery for a specific donor at a specific time.
  ///
  /// This method sets up a Firestore stream to listen for changes in the
  /// `deliveries` collection. It filters deliveries based on the provided
  /// [donorId] & [recipientId] pair, type and last midnight timestamp to get
  /// "today's" delivery.
  ///
  /// The method returns a `Stream` of `DeliveryDto?`. Each `DeliveryDto?` in
  /// the `Stream` represents a delivery for the donor. The `Stream` emits a new
  /// `DeliveryDto?` whenever there is a change in the delivery for the donor.
  ///
  /// The `where` method is used to filter the deliveries based on the donor ID,
  /// the type of the delivery, and the time of the last midnight timestamp.
  /// The `snapshots` method is used to listen for changes in the `deliveries`
  /// collection.
  /// The `map` method is used to transform the snapshots into  `DeliveryDto?`
  /// objects.
  Stream<DeliveryDto?> observeDelivery({
    required String donorId,
    required String recipientId,
  }) {
    return _observeTodaysDeliveries(
      donorId: donorId,
      recipientId: recipientId,
      type: DeliveryTypeDto.foodDelivery,
    ).map((deliveries) {
      // Manual donation entries share this query but must not drive the overview
      // status card, so skip them client-side (older docs have no such field).
      return deliveries.firstWhereOrNull((delivery) => delivery.manualDonation != true);
    });
  }

  /// Observes box returns for the given [donorId] & [recipientId] pair that are
  /// due today or later.
  ///
  /// The backend moves the delivery date of a box return to the next business
  /// day. Matching only today would hide a return on the day the charity sends
  /// it. So this includes upcoming returns too, and the caller filters them by
  /// state. Emits an empty list when there is no such return. Several returns
  /// can be open at once, so all matches are returned instead of a single one.
  Stream<Iterable<DeliveryDto>> observeBoxDeliveries({
    required String donorId,
    required String recipientId,
  }) {
    final snapshots = _boxDeliveriesDueFromToday(
      donorId: donorId,
      recipientId: recipientId,
    ).snapshots();

    return snapshots.map((snapshot) => snapshot.docs.map((doc) => doc.data()));
  }

  /// Adds [foodBoxes] to an open box return of the [donorId] & [recipientId]
  /// pair, or creates a new box return when there is none.
  ///
  /// A box return is open while it is accepted, so before the boxes are picked
  /// up or delivered. Adding boxes to a later state would put them on a trip
  /// they are not part of, and a finished return never moves them. When
  /// several returns are open, the one due first is used.
  ///
  /// A new return gets the first free id from [baseId], [baseId]-2, [baseId]-3
  /// and so on, and is built by [createDelivery].
  ///
  /// Firestore transactions on the client cannot run queries. So the open
  /// return is looked up first, and the transaction reads it again to make
  /// sure it is still open before adding to it.
  ///
  /// Returns `true` if the boxes were saved.
  Future<bool> saveBoxDelivery({
    required String donorId,
    required String recipientId,
    required String baseId,
    required List<FoodBoxDeliveryDto> foodBoxes,
    required DeliveryDto Function(String id) createDelivery,
  }) async {
    try {
      final snapshot = await _boxDeliveriesDueFromToday(
        donorId: donorId,
        recipientId: recipientId,
      ).get(const GetOptions(source: Source.server));
      final openReturn = snapshot.docs
          .where((doc) => doc.data().state == DeliveryStateDto.accepted)
          .sortedBy((doc) => doc.data().deliveryDate)
          .firstOrNull;

      return await FirebaseFirestore.instance.runTransaction((transaction) async {
        if (openReturn != null) {
          final current = await transaction.get(openReturn.reference);
          final delivery = current.data();
          if (delivery != null && delivery.state == DeliveryStateDto.accepted) {
            final total = delivery.foodBoxes.toCountMap()..addCounts(foodBoxes);
            transaction.update(current.reference, {
              'foodBoxes': total.entries
                  .map((e) => FoodBoxDeliveryDto(foodBoxId: e.key, count: e.value).toJson())
                  .toList(),
            });
            return true;
          }
        }

        for (var attempt = 1; ; attempt++) {
          final id = attempt == 1 ? baseId : '$baseId-$attempt';
          final reference = _collection.doc(id);
          final existing = await transaction.get(reference);
          if (!existing.exists) {
            transaction.set(reference, createDelivery(id));
            return true;
          }
        }
      });
    } catch (_) {
      return false;
    }
  }

  /// Box returns of the [donorId] & [recipientId] pair that are due today or
  /// later. The delivery date of an open box return is always in this range,
  /// because it is the day of the pickup.
  Query<DeliveryDto> _boxDeliveriesDueFromToday({
    required String donorId,
    required String recipientId,
  }) {
    return _collection
        .where('donorId', isEqualTo: donorId)
        .where('recipientId', isEqualTo: recipientId)
        .where('type', isEqualTo: DeliveryTypeDto.boxDelivery.toJson())
        .where('deliveryDate', isGreaterThanOrEqualTo: DateTimeUtils.lastMidnight());
  }

  /// Observes today's deliveries of the given [type] for the [donorId] &
  /// [recipientId] pair. "Today" is the day of the last local midnight.
  Stream<Iterable<DeliveryDto>> _observeTodaysDeliveries({
    required String donorId,
    required String recipientId,
    required DeliveryTypeDto type,
  }) {
    final snapshots = _collection
        .where('donorId', isEqualTo: donorId)
        .where('recipientId', isEqualTo: recipientId)
        .where('type', isEqualTo: type.toJson())
        .whereTime('deliveryDate', DateTimeUtils.lastMidnight())
        .snapshots();

    return snapshots.map((snapshot) => snapshot.docs.map((doc) => doc.data()));
  }

  /// Returns a [Future] that completes with a [DeliveryDto] object with a
  /// given [deliveryId].
  Future<DeliveryDto?> getDeliveryById(String deliveryId) async {
    final snapshot = await _collection.doc(deliveryId).get(const GetOptions(source: Source.server));
    return snapshot.data();
  }

  /// Observes a specific delivery by its ID.
  ///
  /// This method sets up a Firestore stream to listen for changes in a
  /// specific delivery document. Returns a `Stream` of `DeliveryDto?` that
  /// emits whenever the delivery document changes.
  Stream<DeliveryDto?> observeDeliveryById(String deliveryId) {
    return _collection.doc(deliveryId).snapshots().map((snapshot) => snapshot.data());
  }

  /// Updates the 'state' field of a delivery document identified by the
  /// specified [id] with the provided [state] value.
  Future<bool> updateDeliveryState(String id, DeliveryStateDto state) async {
    return await _collection.doc(id).update({'state': state.toJson()}).toSuccess();
  }

  /// Records that the recipient confirmed the pickup for the delivery with the
  /// given [id]. Writes through a typed DTO so the field name and timestamp
  /// conversion come from generated code.
  Future<bool> confirmPickup(String id) {
    final update = DeliveryPickupConfirmationUpdateDto(
      pickupConfirmation: DeliveryPickupConfirmationDto(
        pickupConfirmedAt: DateTime.now(),
      ),
    );
    return _collection.doc(id).update(update.toJson()).toSuccess();
  }

  /// Sets up a Firestore stream to listen for changes in the `deliveries`
  /// collection, filtering deliveries based on the provided pair of [donorId]
  /// and [recipientId].
  ///
  /// Additional parameters may be used to filter response. Specify [limit] to
  /// return as much deliveries from Firestore. Use [from] to filter items
  /// delivered after (including) this date. Use [to] to filter items
  /// delivered before (excluding) this date.
  Stream<Iterable<DeliveryDto>> observeDeliveries({
    required String donorId,
    required String recipientId,
    int? limit,
    DateTime? from,
    DateTime? to,
  }) {
    var query = _collection.orderBy('deliveryDate', descending: true).where(_hasEntity(donorId, recipientId));

    if (limit != null) {
      query = query.limit(limit);
    }

    if (from != null) {
      query = query.where(
        'deliveryDate',
        isGreaterThanOrEqualTo: from,
      );
    }

    if (to != null) {
      query = query.where(
        'deliveryDate',
        isLessThan: to,
      );
    }

    return query.snapshots().map((snapshot) => snapshot.docs.map((document) => document.data()));
  }

  /// Fetches deliveries with pagination support using cursor-based pagination.
  ///
  /// Pass the previous page's last delivery as [startAfter] to fetch the next
  /// page, or null for the first page. Specify [limit] to control page size.
  ///
  /// The query orders by date and then by document id, so deliveries that share
  /// the same date still have a stable, unique order. This lets the cursor land
  /// exactly after the last delivery instead of skipping same-date siblings.
  Future<Iterable<DeliveryDto>> getDeliveriesPage({
    required String donorId,
    required String recipientId,
    required DeliveryPageCursor? startAfter,
    required int limit,
  }) async {
    var query = _collection
        .orderBy('deliveryDate', descending: true)
        .orderBy(FieldPath.documentId)
        .where(_hasEntity(donorId, recipientId));

    if (startAfter != null) {
      query = query.startAfter([startAfter.deliveryDate, startAfter.deliveryId]);
    }

    query = query.limit(limit);

    final snapshot = await query.get();
    return snapshot.docs.map((doc) => doc.data());
  }

  /// Adds [meals] to the delivery with given [id]. Then recalculates foodboxes
  /// for the same delivery. Returns a future with true when operation succeeds
  /// and false otherwise.
  Future<bool> addMealsAndBoxes(
    String id,
    Iterable<MealDto> meals,
    Map<String, int> boxes,
  ) async {
    final addMealsSuccess = await addMeals(id, meals);

    if (!addMealsSuccess) {
      return false;
    }

    // Get the existing delivery and merge the new food box data
    final delivery = await getDeliveryById(id);
    final foodBoxesCount = delivery?.foodBoxes.toCountMap() ?? <String, int>{};
    for (final box in boxes.entries) {
      foodBoxesCount[box.key] = (foodBoxesCount[box.key] ?? 0) + box.value;
    }

    final foodBoxes = foodBoxesCount.entries.map(
      (e) => FoodBoxDeliveryDto(
        foodBoxId: e.key,
        count: e.value,
      ),
    );

    final updateData = <String, dynamic>{
      'foodBoxes': foodBoxes.map((e) => e.toJson()).toList(),
    };

    // Mark delivery for server-side box transfer (via Cloud Function).
    // Skip if already transferred to avoid resetting it back to false.
    if (delivery?.foodBoxesTransferred != true) {
      updateData['foodBoxesTransferred'] = false;
    }

    return _collection.doc(id).update(updateData).toSuccess();
  }

  /// Adds [meals] to the delivery with the given [id] without touching food
  /// boxes. Used by the manual donation entry flow, which has no boxes.
  /// Returns true on success.
  Future<bool> addMeals(String id, Iterable<MealDto> meals) {
    return _collection.doc(id).update({
      'meals': FieldValue.arrayUnion(
        meals.map((e) => e.toJson()).toList(),
      ),
    }).toSuccess();
  }

  /// Creates a delivery from the given [dto] instance.
  /// Returns a future with true when operation succeeds and false otherwise.
  Future<bool> createDelivery(DeliveryDto dto) {
    return _collection //
        .doc(dto.id)
        .set(dto)
        .toSuccess();
  }

  /// Observes active deliveries (not yet delivered or cancelled) for a given
  /// donor-recipient pair.
  Stream<Iterable<DeliveryDto>> observeActiveDeliveries({
    required String donorId,
    required String recipientId,
  }) {
    final activeStates = [
      DeliveryStateDto.accepted.toJson(),
      DeliveryStateDto.onWayToPickUp.toJson(),
      DeliveryStateDto.inDelivery.toJson(),
    ];

    final query = _collection
        .where(
          Filter.and(
            Filter('state', whereIn: activeStates),
            Filter('donorId', isEqualTo: donorId),
            Filter('recipientId', isEqualTo: recipientId),
          ),
        )
        .where('deliveryDate', isGreaterThanOrEqualTo: DateTimeUtils.lastMidnight());

    return query.snapshots().map((snapshot) => snapshot.docs.map((doc) => doc.data()));
  }

  /// Prepares a filter to get only deliveries of the offered food for the given
  /// [donorId] and [recipientId]. Also filters deliveries with only valid
  /// (offered, accepted, in-delivery and delivered) states.
  Filter _hasEntity(String donorId, String recipientId) {
    return Filter.and(
      Filter.and(
        Filter('donorId', isEqualTo: donorId),
        Filter('recipientId', isEqualTo: recipientId),
      ),
      Filter(
        'state',
        whereIn: _validHistoryStates,
      ),
    );
  }
}
