import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/id_generator.dart';
import '../../models/listing_model.dart';
import '../../providers/listing_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/profile_provider.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/listing_image.dart';
import '../../widgets/ngo_ui.dart' show NgoPill;

class CreateListingScreen extends ConsumerStatefulWidget {
  /// When provided, the wizard edits this listing instead of creating one.
  final ListingModel? listing;

  const CreateListingScreen({
    super.key,
    this.listing,
  });

  @override
  ConsumerState<CreateListingScreen> createState() =>
      _CreateListingScreenState();
}

class _CreateListingScreenState
    extends ConsumerState<CreateListingScreen> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _quantityController = TextEditingController();
  final _addressController = TextEditingController();
  final _pickupWindowController = TextEditingController();
  final _notesController = TextEditingController();

  final ImagePicker _imagePicker = ImagePicker();

  int _currentStep = 0;

  String? _selectedCategory;
  DateTime? _expiryDate;

  bool _allowPartialClaims = false;
  bool _isSubmitting = false;
  bool _locating = false;

  double? _pickupLatitude;
  double? _pickupLongitude;

  final List<XFile> _selectedImages = [];

  List<String> _existingImageUrls = const [];

  bool get _isEditing => widget.listing != null;

  /*
   * IMPORTANT:
   * These values must match FoodCategory.java exactly.
   */
  final List<String> _categories = [
    'FRUITS',
    'VEGETABLES',
    'BAKERY',
    'DAIRY',
    'MEAT',
    'PREPARED_FOOD',
    'BEVERAGES',
    'OTHER',
  ];

  @override
  void initState() {
    super.initState();

    final listing = widget.listing;

    if (listing == null) {
      return;
    }

    _titleController.text = listing.title;
    _descriptionController.text = listing.description ?? '';
    _quantityController.text = _quantityLabel(listing.quantityKg);
    _addressController.text = listing.pickupAddress;
    _pickupWindowController.text = listing.pickupWindow;
    _notesController.text = listing.pickupNotes ?? '';
    _selectedCategory = listing.category;
    _expiryDate = listing.expiryDate;
    _allowPartialClaims = listing.allowPartialClaims;
    _pickupLatitude = listing.pickupLatitude;
    _pickupLongitude = listing.pickupLongitude;
    _existingImageUrls = List<String>.of(listing.imageUrls);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _quantityController.dispose();
    _addressController.dispose();
    _pickupWindowController.dispose();
    _notesController.dispose();

    super.dispose();
  }

  // ------------------------------------------------------------
  // STEP VALIDATION
  // ------------------------------------------------------------

  bool _validateCurrentStep() {
    switch (_currentStep) {
      case 0:
        if (_titleController.text.trim().isEmpty) {
          _showError('Please enter a donation title.');
          return false;
        }

        if (_titleController.text.trim().length > 100) {
          _showError(
            'Donation title cannot exceed 100 characters.',
          );
          return false;
        }

        if (_selectedCategory == null) {
          _showError('Please select a food category.');
          return false;
        }

        final quantity = double.tryParse(
          _quantityController.text.trim(),
        );

        if (quantity == null || quantity <= 0) {
          _showError(
            'Please enter a valid quantity.',
          );
          return false;
        }

        if (quantity > 10000) {
          _showError(
            'Quantity cannot exceed 10,000 kg.',
          );
          return false;
        }

        return true;

      case 1:
        if (_expiryDate == null) {
          _showError(
            'Please select an expiry date.',
          );
          return false;
        }

        if (_descriptionController.text.length > 500) {
          _showError(
            'Description cannot exceed 500 characters.',
          );
          return false;
        }

        return true;

      case 2:
        if (_addressController.text.trim().isEmpty) {
          _showError(
            'Please enter the pickup address.',
          );
          return false;
        }

        if (_pickupWindowController.text.trim().isEmpty) {
          _showError(
            'Please enter the pickup window.',
          );
          return false;
        }

        if (_notesController.text.length > 300) {
          _showError(
            'Pickup notes cannot exceed 300 characters.',
          );
          return false;
        }

        return true;

      case 3:
        return true;

      default:
        return false;
    }
  }

  void _nextStep() {
    if (!_validateCurrentStep()) {
      return;
    }

    if (_currentStep < 3) {
      setState(() {
        _currentStep++;
      });
    } else {
      _submitListing();
    }
  }

  void _previousStep() {
    if (_currentStep == 0) {
      context.pop();
      return;
    }

    setState(() {
      _currentStep--;
    });
  }

  // ------------------------------------------------------------
  // EXPIRY DATE
  // ------------------------------------------------------------

  Future<void> _selectExpiryDate() async {
    final now = DateTime.now();
    final firstDate = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));

    final current = _expiryDate;

    final initialDate =
        current != null && current.isAfter(firstDate)
            ? current
            : firstDate;

    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: now.add(
        const Duration(days: 365),
      ),
    );

    if (selected == null) {
      return;
    }

    setState(() {
      _expiryDate = DateTime(
        selected.year,
        selected.month,
        selected.day,
        23,
        59,
      );
    });
  }

  // ------------------------------------------------------------
  // PICKUP LOCATION
  // ------------------------------------------------------------

  Future<void> _pinPickupLocation() async {
    setState(() {
      _locating = true;
    });

    final result = await ref
        .read(locationServiceProvider)
        .getCurrentLocation();

    if (!mounted) {
      return;
    }

    setState(() {
      _locating = false;
    });

    if (!result.hasPosition) {
      _showError(result.message);
      return;
    }

    setState(() {
      _pickupLatitude = result.latitude;
      _pickupLongitude = result.longitude;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pickup location pinned.'),
      ),
    );
  }

  void _clearPickupLocation() {
    setState(() {
      _pickupLatitude = null;
      _pickupLongitude = null;
    });
  }

  // ------------------------------------------------------------
  // CAMERA / GALLERY
  // ------------------------------------------------------------

  Future<void> _showImageSourcePicker() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.camera_alt,
                ),
                title: const Text(
                  'Take a photo',
                ),
                onTap: () {
                  Navigator.pop(context);
                  _takePhoto();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_library,
                ),
                title: const Text(
                  'Choose from gallery',
                ),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromGallery();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _takePhoto() async {
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );

      if (image == null) {
        return;
      }

      setState(() {
        _selectedImages.add(image);
      });
    } catch (e) {
      _showError(
        'Unable to open the camera.',
      );
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final images =
      await _imagePicker.pickMultiImage(
        imageQuality: 80,
      );

      if (images.isEmpty) {
        return;
      }

      setState(() {
        _selectedImages.addAll(images);
      });
    } catch (e) {
      _showError(
        'Unable to open the gallery.',
      );
    }
  }

  void _removeImage(int index) {
    setState(() {
      _selectedImages.removeAt(index);
    });
  }

  // ------------------------------------------------------------
  // CREATE / UPDATE LISTING
  // ------------------------------------------------------------

  Future<void> _submitListing() async {
    if (!_validateCurrentStep()) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final repository =
      ref.read(listingRepositoryProvider);

      final imageObjectKeys = <String>[];
      final localImagePaths = <String>[];

      // Upload selected photos first. If the connection drops part-way through,
      // hand the remaining local files to the repository so they can be staged
      // in the offline outbox and uploaded during sync.
      for (var i = 0; i < _selectedImages.length; i++) {
        final image = _selectedImages[i];
        try {
          final objectKey =
          await repository.uploadImage(image);

          if (objectKey != null &&
              objectKey.trim().isNotEmpty) {
            imageObjectKeys.add(objectKey);
          }
        } catch (error) {
          if (!isOfflineFailure(error)) {
            rethrow;
          }
          localImagePaths.addAll(
            _selectedImages.sublist(i).map((selected) => selected.path),
          );
          break;
        }
      }

      final quantity = double.parse(
        _quantityController.text.trim(),
      );

      final description =
          _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim();
      final pickupNotes =
          _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim();

      var queuedOffline = false;

      if (_isEditing) {
        final body = <String, dynamic>{
          'title': _titleController.text.trim(),
          'description': description,
          'category': _selectedCategory!,
          'quantityKg': quantity,
          'expiryDate': _expiryDate!.toIso8601String(),
          'pickupAddress': _addressController.text.trim(),
          'pickupLatitude': _pickupLatitude,
          'pickupLongitude': _pickupLongitude,
          'pickupWindow':
              _pickupWindowController.text.trim(),
          'pickupNotes': pickupNotes,
          'allowPartialClaims': _allowPartialClaims,
        };

        // Only replace photos when the donor picked new ones, otherwise the
        // existing images stay attached to the listing.
        if (imageObjectKeys.isNotEmpty ||
            localImagePaths.isNotEmpty) {
          if (imageObjectKeys.isNotEmpty) {
            body['imageObjectKeys'] = imageObjectKeys;
          }
          body['imageCaptions'] = <String>[];
        }

        queuedOffline = await repository.updateListing(
          widget.listing!.id,
          body: body,
          localImagePaths: localImagePaths,
          expectedUpdatedAt:
              widget.listing!.updatedAt?.toIso8601String(),
        );
      } else {
        final created = await repository.createListing(
          title: _titleController.text.trim(),
          description: description,
          category: _selectedCategory!,
          quantityKg: quantity,
          expiryDate: _expiryDate!,
          pickupAddress:
          _addressController.text.trim(),
          pickupLatitude: _pickupLatitude,
          pickupLongitude: _pickupLongitude,
          pickupWindow:
          _pickupWindowController.text.trim(),
          pickupNotes: pickupNotes,
          allowPartialClaims:
          _allowPartialClaims,
          imageObjectKeys: imageObjectKeys,
          localImagePaths: localImagePaths,
          imageCaptions: const [],
        );
        queuedOffline = isLocalId(created.id);
      }

      ref.invalidate(listingsProvider);
      ref.invalidate(myListingsProvider);
      ref.invalidate(donorStatsProvider);

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            queuedOffline
                ? (_isEditing
                    ? 'Offline changes saved and queued for sync.'
                    : 'Donation saved offline and queued to publish.')
                : (_isEditing
                    ? 'Donation updated successfully.'
                    : 'Donation published successfully.'),
          ),
        ),
      );

      context.pop(_isEditing ? true : null);
    } catch (e) {
      if (!mounted) {
        return;
      }

      _showError(
        e.toString().replaceFirst(
          'Exception: ',
          '',
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  // ------------------------------------------------------------
  // UI HELPERS
  // ------------------------------------------------------------

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.danger,
      ),
    );
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }

  InputDecoration _inputDecoration(
      String label, {
        String? hint,
      }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: AppColors.surface,
      labelStyle: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: AppColors.muted,
      ),
      hintStyle: const TextStyle(
        fontSize: 13.5,
        color: AppColors.muted,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.brandGreen,
          width: 1.6,
        ),
      ),
    );
  }

  String _stepTitle() {
    switch (_currentStep) {
      case 0:
        return 'Listing details';
      case 1:
        return 'Freshness & description';
      case 2:
        return 'Pickup & logistics';
      case 3:
        return 'Photos & review';
      default:
        return _isEditing ? 'Edit listing' : 'Create listing';
    }
  }

  String _stepDescription() {
    switch (_currentStep) {
      case 0:
        return 'Tell NGOs what surplus food you have today.';
      case 1:
        return 'Share the best-before date so NGOs can plan.';
      case 2:
        return 'Where and when should the NGO collect it?';
      case 3:
        return 'Add a photo and check everything looks right.';
      default:
        return '';
    }
  }

  String _nextLabel() {
    switch (_currentStep) {
      case 0:
        return 'Next: Freshness';
      case 1:
        return 'Next: Logistics';
      case 2:
        return 'Next: Photos';
      default:
        return _isEditing ? 'Save Changes' : 'Publish Listing';
    }
  }

  // ------------------------------------------------------------
  // STEP 1
  // ------------------------------------------------------------

  Widget _buildFoodStep() {
    return Column(
      crossAxisAlignment:
      CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _titleController,
          decoration: _inputDecoration(
            'Listing title',
            hint: 'e.g. Fresh artisan bread',
          ),
          maxLength: 100,
        ),

        const SizedBox(height: 16),

        DropdownButtonFormField<String>(
          initialValue: _selectedCategory,
          decoration: _inputDecoration(
            'Category',
          ),
          items: _categories.map(
                (category) {
              return DropdownMenuItem<String>(
                value: category,
                child: Text(
                  category.replaceAll('_', ' '),
                ),
              );
            },
          ).toList(),
          onChanged: (value) {
            setState(() {
              _selectedCategory = value;
            });
          },
        ),

        const SizedBox(height: 16),

        TextFormField(
          controller: _quantityController,
          keyboardType:
          const TextInputType.numberWithOptions(
            decimal: true,
          ),
          decoration: _inputDecoration(
            'Quantity (kg)',
            hint: 'e.g. 25',
          ),
        ),

        const SizedBox(height: 24),

        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.warningSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.gold.withValues(alpha: 0.35),
            ),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NgoPill(
                label: 'Tip',
                icon: Icons.lightbulb_outline_rounded,
                background: AppColors.gold,
                foreground: AppColors.brandGreenDark,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Radical Reliability',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.amber,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Accurate quantities and best-before dates help '
                      'NGOs plan a smooth pickup. You can refine the '
                      'details in the next steps.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------
  // STEP 2
  // ------------------------------------------------------------

  Widget _buildExpiryStep() {
    return Column(
      crossAxisAlignment:
      CrossAxisAlignment.start,
      children: [
        const Text(
          'Best before',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),

        const SizedBox(height: 8),

        SizedBox(
          width: double.infinity,
          height: 54,
          child: OutlinedButton.icon(
            onPressed: _selectExpiryDate,
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.surface,
              side: const BorderSide(color: AppColors.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            icon: const Icon(
              Icons.calendar_today_rounded,
              size: 19,
              color: AppColors.brandGreen,
            ),
            label: Text(
              _expiryDate == null
                  ? 'Select best-before date'
                  : '${_expiryDate!.day}/'
                  '${_expiryDate!.month}/'
                  '${_expiryDate!.year}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ),
        ),

        const SizedBox(height: 20),

        TextFormField(
          controller: _descriptionController,
          maxLines: 5,
          maxLength: 500,
          decoration: _inputDecoration(
            'Description (optional)',
            hint:
            'Describe the food, condition, packaging, etc.',
          ),
        ),

        const SizedBox(height: 8),

        const Text(
          'Example: Fresh vegetables packed today and ready for collection.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: AppColors.muted,
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------
  // STEP 3
  // ------------------------------------------------------------

  Widget _buildPickupStep() {
    return Column(
      crossAxisAlignment:
      CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _addressController,
          maxLines: 3,
          decoration: _inputDecoration(
            'Pickup address',
            hint:
            'Enter the address where the food can be collected',
          ),
        ),

        const SizedBox(height: 12),

        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                _locating ? null : _pinPickupLocation,
                icon: _locating
                    ? const SizedBox(
                  width: 16,
                  height: 16,
                  child:
                  CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
                    : const Icon(Icons.my_location),
                label: Text(
                  _pickupLatitude == null
                      ? 'Pin pickup location'
                      : 'Update pickup location',
                ),
              ),
            ),
            if (_pickupLatitude != null) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Remove pinned location',
                onPressed: _clearPickupLocation,
                icon: const Icon(Icons.close),
              ),
            ],
          ],
        ),

        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _pickupLatitude != null &&
                _pickupLongitude != null
                ? 'Pinned: '
                '${_pickupLatitude!.toStringAsFixed(5)}, '
                '${_pickupLongitude!.toStringAsFixed(5)}'
                : 'Pin the pickup location so NGOs can find '
                'this donation on the map.',
            style:
            Theme.of(context).textTheme.bodySmall,
          ),
        ),

        const SizedBox(height: 20),

        TextFormField(
          controller:
          _pickupWindowController,
          decoration: _inputDecoration(
            'Pickup window',
            hint: 'e.g. 09:00 - 12:00',
          ),
        ),

        const SizedBox(height: 20),

        TextFormField(
          controller: _notesController,
          maxLines: 4,
          maxLength: 300,
          decoration: _inputDecoration(
            'Pickup notes',
            hint:
            'Any instructions for the NGO?',
          ),
        ),

        const SizedBox(height: 12),

        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Allow partial claims',
          ),
          subtitle: const Text(
            'NGOs can claim only part of the donation.',
          ),
          value: _allowPartialClaims,
          onChanged: (value) {
            setState(() {
              _allowPartialClaims = value;
            });
          },
        ),
      ],
    );
  }

  // ------------------------------------------------------------
  // STEP 4
  // ------------------------------------------------------------

  Widget _buildPhotosStep() {
    return Column(
      crossAxisAlignment:
      CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton.icon(
            onPressed: _showImageSourcePicker,
            icon: const Icon(
              Icons.add_a_photo_outlined,
              size: 20,
            ),
            label: const Text('Add a photo'),
          ),
        ),

        const SizedBox(height: 8),

        const Text(
          'Photos help NGOs understand the donation and claim faster.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: AppColors.muted,
          ),
        ),

        if (_isEditing && _existingImageUrls.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text(
            'Current photos',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ListingImage(
              imageUrls: _existingImageUrls,
              width: double.infinity,
              height: 148,
              borderRadius: 14,
              iconSize: 46,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Adding a new photo will replace the current ones.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: AppColors.muted,
            ),
          ),
        ],

        const SizedBox(height: 20),

        if (_selectedImages.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border.all(
                color: AppColors.outline,
              ),
              borderRadius:
              BorderRadius.circular(16),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  size: 50,
                  color: AppColors.muted,
                ),
                SizedBox(height: 12),
                Text(
                  'No photos added yet',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'You can publish without a photo, but listings '
                  'with photos get more claims.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics:
            const NeverScrollableScrollPhysics(),
            gridDelegate:
            const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: _selectedImages.length,
            itemBuilder: (context, index) {
              final image =
              _selectedImages[index];

              return Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius:
                      BorderRadius.circular(8),
                      child: Image.file(
                        File(image.path),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),

                  Positioned(
                    right: 4,
                    top: 4,
                    child: GestureDetector(
                      onTap: () =>
                          _removeImage(index),
                      child: Container(
                        decoration:
                        const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        padding:
                        const EdgeInsets.all(4),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

        const SizedBox(height: 28),

        const Text(
          'Donation summary',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 12),

        _summaryRow(
          'Food',
          _titleController.text,
        ),

        _summaryRow(
          'Category',
          _selectedCategory
              ?.replaceAll('_', ' ') ??
              '-',
        ),

        _summaryRow(
          'Quantity',
          '${_quantityController.text} kg',
        ),

        _summaryRow(
          'Expiry',
          _expiryDate == null
              ? '-'
              : '${_expiryDate!.day}/'
              '${_expiryDate!.month}/'
              '${_expiryDate!.year}',
        ),

        _summaryRow(
          'Pickup',
          _addressController.text,
        ),
      ],
    );
  }

  Widget _summaryRow(
      String label,
      String value,
      ) {
    return Padding(
      padding:
      const EdgeInsets.symmetric(
        vertical: 7,
      ),
      child: Row(
        crossAxisAlignment:
        CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------

  Widget _buildCurrentStep() {
    switch (_currentStep) {
      case 0:
        return _buildFoodStep();

      case 1:
        return _buildExpiryStep();

      case 2:
        return _buildPickupStep();

      case 3:
        return _buildPhotosStep();

      default:
        return const SizedBox();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mint,
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: const BrandWordmark(logoSize: 26),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _isSubmitting ? null : _previousStep,
        ),
        actions: [
          if (_isEditing)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: NgoPill(
                  label: 'Editing',
                  icon: Icons.edit_outlined,
                  background: AppColors.warningSoft,
                  foreground: AppColors.amber,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Step ${_currentStep + 1} of 4',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: AppColors.brandGreen,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${((_currentStep + 1) * 25)}%',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: (_currentStep + 1) / 4,
                      minHeight: 8,
                      backgroundColor: AppColors.outline,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.brandGreen,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _stepTitle(),
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      letterSpacing: -0.6,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _stepDescription(),
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: _buildCurrentStep(),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(
                  top: BorderSide(color: AppColors.outline),
                ),
              ),
              child: Row(
                children: [
                  if (_currentStep > 0) ...[
                    SizedBox(
                      height: 52,
                      child: OutlinedButton(
                        onPressed:
                            _isSubmitting ? null : _previousStep,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.ink,
                          side: const BorderSide(
                            color: AppColors.outline,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                          ),
                        ),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed:
                            _isSubmitting ? null : _nextStep,
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child:
                                    CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.center,
                                children: [
                                  Text(_nextLabel()),
                                  const SizedBox(width: 6),
                                  Icon(
                                    _currentStep == 3
                                        ? Icons.check_rounded
                                        : Icons.arrow_forward_rounded,
                                    size: 19,
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}