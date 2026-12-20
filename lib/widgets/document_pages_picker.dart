import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/document_pages.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The pages of one document upload: a labelled slot per required side
/// (Front, Back) that must be filled, then the extra pages, then "Add page"
/// while there is room. Tapping a filled side replaces it; × removes a page.
/// Stateless: the upload sheet owns the [draft].
class DocumentPagesPicker extends StatelessWidget {
  const DocumentPagesPicker({
    super.key,
    required this.draft,
    required this.onPickSide,
    required this.onClearSide,
    required this.onAddPage,
    required this.onRemovePage,
    this.enabled = true,
  });

  final DocumentPagesDraft draft;
  final void Function(int side) onPickSide;
  final void Function(int side) onClearSide;
  final VoidCallback onAddPage;
  final void Function(int extra) onRemovePage;
  final bool enabled;

  static const tileWidth = 92.0;
  static const tileHeight = 116.0;

  @override
  Widget build(BuildContext context) {
    final sides = draft.rules.sides;
    final slots = draft.sideSlots;
    final extras = draft.extras;
    final firstExtra = slots.whereType<DocumentPage>().length + 1;
    final tiles = <Widget>[
      for (var i = 0; i < sides.length; i++)
        _PageTile(
          key: Key('doc-page-side-$i'),
          caption: sides[i],
          page: slots[i],
          required: true,
          removeKey: Key('doc-page-side-$i-remove'),
          onTap: enabled ? () => onPickSide(i) : null,
          onRemove: enabled && slots[i] != null ? () => onClearSide(i) : null,
        ),
      for (var i = 0; i < extras.length; i++)
        _PageTile(
          key: Key('doc-page-extra-$i'),
          caption: 'Page ${firstExtra + i}',
          page: extras[i],
          removeKey: Key('doc-page-extra-$i-remove'),
          onRemove: enabled ? () => onRemovePage(i) : null,
        ),
      if (draft.canAddPage)
        _PageTile(
          key: const Key('doc-page-add'),
          caption: 'Add page',
          addTile: true,
          onTap: enabled ? onAddPage : null,
        ),
    ];
    return SizedBox(
      height: tileHeight + 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tiles.length,
        separatorBuilder: (_, _) => SizedBox(width: 10.w),
        itemBuilder: (_, i) => tiles[i],
      ),
    );
  }
}

class _PageTile extends StatelessWidget {
  const _PageTile({
    super.key,
    required this.caption,
    this.page,
    this.removeKey,
    this.required = false,
    this.addTile = false,
    this.onTap,
    this.onRemove,
  });

  final String caption;
  final DocumentPage? page;
  final Key? removeKey;
  final bool required;
  final bool addTile;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final muted = dark ? Colors.white54 : Colors.black45;
    final empty = page == null;
    final accent = required && empty
        ? const Color(0xFFC77D0A)
        : RidenColors.primaryBlue;
    Widget body;
    if (empty) {
      body = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            addTile ? Icons.add : Icons.add_a_photo_outlined,
            color: accent,
            size: 26,
          ),
          SizedBox(height: 6.h),
          Text(
            addTile ? 'Add page' : 'Add $caption',
            textAlign: TextAlign.center,
            style: AppTypography.label(accent),
          ),
        ],
      );
    } else if (page!.isPdf) {
      body = Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.picture_as_pdf_outlined, color: muted, size: 30),
            const SizedBox(height: 6),
            Text(
              page!.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.label(muted).copyWith(fontSize: 10),
            ),
          ],
        ),
      );
    } else {
      body = Image.memory(
        page!.bytes,
        fit: BoxFit.cover,
        width: DocumentPagesPicker.tileWidth,
        height: DocumentPagesPicker.tileHeight,
        cacheWidth: 276,
        errorBuilder: (_, _, _) => Icon(Icons.image_outlined, color: muted),
      );
    }
    return SizedBox(
      width: DocumentPagesPicker.tileWidth,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              GestureDetector(
                onTap: onTap,
                child: Container(
                  width: DocumentPagesPicker.tileWidth,
                  height: DocumentPagesPicker.tileHeight,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(14.r),
                    border: Border.all(
                      color: empty
                          ? accent.withValues(alpha: 0.6)
                          : Colors.white.withValues(alpha: dark ? 0.1 : 0.4),
                      width: empty ? 1.4 : 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: body,
                ),
              ),
              if (onRemove != null)
                Positioned(
                  top: -6,
                  right: -6,
                  child: GestureDetector(
                    key: removeKey,
                    onTap: onRemove,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: Color(0xFFD64545),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 6.h),
          Text(
            addTile ? '' : caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.label(addTile ? muted : fg),
          ),
        ],
      ),
    );
  }
}

/// The pages already on file, read-only (an upload replaces them all).
class DocumentPagesOnFile extends StatelessWidget {
  const DocumentPagesOnFile({
    super.key,
    required this.pages,
    this.loadThumbnails = true,
  });

  final List<DocumentPageInfo> pages;

  /// False in tests (no network images).
  final bool loadThumbnails;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? Colors.white.withValues(alpha: 0.6) : Colors.black54;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          pages.length == 1
              ? 'On file now: 1 page'
              : 'On file now: ${pages.length} pages',
          style: AppTypography.bodySmall(muted),
        ),
        SizedBox(height: 8.h),
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: pages.length,
            separatorBuilder: (_, _) => SizedBox(width: 8.w),
            itemBuilder: (_, i) {
              final p = pages[i];
              Widget icon(IconData d) => Icon(d, size: 20, color: muted);
              final thumb = p.thumbnailUrl;
              return ClipRRect(
                borderRadius: BorderRadius.circular(8.r),
                child: Container(
                  key: Key('doc-page-on-file-$i'),
                  width: 46,
                  height: 56,
                  color: dark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.05),
                  alignment: Alignment.center,
                  child: p.isPdf
                      ? icon(Icons.picture_as_pdf_outlined)
                      : (thumb != null && loadThumbnails)
                      ? Image.network(
                          ApiConstants.fileUrl(thumb),
                          width: 46,
                          height: 56,
                          fit: BoxFit.cover,
                          cacheWidth: 138,
                          errorBuilder: (_, _, _) => icon(Icons.image_outlined),
                        )
                      : icon(Icons.image_outlined),
                ),
              );
            },
          ),
        ),
        SizedBox(height: 6.h),
        Text(
          'Uploading again replaces every page on file, so add all of them.',
          style: AppTypography.bodySmall(muted).copyWith(height: 1.35),
        ),
      ],
    );
  }
}
