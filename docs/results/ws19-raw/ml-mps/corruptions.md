# Synthetic corruption check

SYNTHETIC corruptions on held-out images. Not a road test. Not Arkansas. 600 held-out images, strength 0.7, seed 17.

## ~/.capy/work/ws19/mlrun/smoke-mps/r1_rscd_noaug.pt

| Condition | material | friction | uneven | mean |
|---|---|---|---|---|
| clean | 0.873 | 0.783 | 0.720 | 0.792 |
| dash_crop | 0.871 | 0.697 | 0.682 | 0.750 |
| rolling_exposure | 0.869 | 0.772 | 0.715 | 0.785 |
| white_balance | 0.841 | 0.580 | 0.613 | 0.678 |
| fog | 0.799 | 0.663 | 0.539 | 0.667 |
| rain_streaks | 0.806 | 0.658 | 0.659 | 0.708 |
| glare | 0.863 | 0.712 | 0.628 | 0.735 |
| low_light | 0.740 | 0.435 | 0.514 | 0.563 |
| motion_blur | 0.856 | 0.655 | 0.667 | 0.726 |
| jpeg | 0.852 | 0.765 | 0.697 | 0.771 |

## ~/.capy/work/ws19/mlrun/smoke-mps/r2_rscd_strongaug.pt

| Condition | material | friction | uneven | mean |
|---|---|---|---|---|
| clean | 0.799 | 0.692 | 0.667 | 0.719 |
| dash_crop | 0.761 | 0.692 | 0.641 | 0.698 |
| rolling_exposure | 0.789 | 0.677 | 0.664 | 0.710 |
| white_balance | 0.797 | 0.665 | 0.634 | 0.699 |
| fog | 0.818 | 0.593 | 0.593 | 0.668 |
| rain_streaks | 0.772 | 0.645 | 0.664 | 0.694 |
| glare | 0.787 | 0.647 | 0.644 | 0.693 |
| low_light | 0.769 | 0.555 | 0.616 | 0.646 |
| motion_blur | 0.761 | 0.585 | 0.651 | 0.666 |
| jpeg | 0.789 | 0.687 | 0.669 | 0.715 |

