<template>
  <q-page class="q-pa-md pp-manual-page">
    <div class="pp-manual-container">
      <header class="row items-center justify-between q-gutter-sm q-pb-sm pp-manual-header">
        <div class="row items-center q-gutter-x-sm min-width-0">
          <q-icon name="ph ph-book-open" size="28px" color="primary" />
          <h1 class="text-h5 text-weight-bold q-ma-none" :class="{ 'locale-bn': lang === 'bn' }">
            {{ lang === 'bn' ? 'প্রক্সি পারচেজ — ব্যবহারকারী ম্যানুয়াল' : 'Proxy Purchase — User Manual' }}
          </h1>
        </div>
        <TfSegmented v-model="lang" :options="langOptions" aria-label="Manual language" />
      </header>

      <q-separator class="q-mb-md pp-manual-sep" />

      <div class="pp-manual-body">
        <!-- LEFT COLUMN: CHAPTER & SUB-TOPIC LIST -->
        <aside class="pp-manual-toc">
          <nav class="pp-manual-nav-box" aria-label="Manual sections">
            <div class="pp-manual-nav-title" :class="{ 'locale-bn': lang === 'bn' }">
              {{ lang === 'bn' ? 'অধ্যায়সমূহ' : 'Chapters' }}
            </div>
            <div class="column q-gutter-y-xs">
              <div v-for="sec in tocSections" :key="sec.id">
                <button
                  type="button"
                  class="pp-nav-item"
                  :class="{
                    'is-active': activeSection === sec.id,
                    'locale-bn': lang === 'bn',
                  }"
                  @click="selectSection(sec.id)"
                >
                  <q-icon :name="sec.icon" size="18px" class="flex-shrink-0" />
                  <span class="pp-nav-label">{{ sec.label }}</span>
                </button>

                <div v-if="sec.subtopics?.length" class="pp-nav-sublist">
                  <button
                    v-for="sub in sec.subtopics"
                    :key="sub.id"
                    type="button"
                    class="pp-nav-subitem"
                    :class="{
                      'is-active': activeSubtopic === sub.id && activeSection === sec.id,
                      'locale-bn': lang === 'bn',
                    }"
                    @click="selectSubtopic(sec.id, sub.id)"
                  >
                    {{ sub.label }}
                  </button>
                </div>
              </div>
            </div>
          </nav>
        </aside>

        <!-- RIGHT COLUMN: SELECTED CHAPTER DETAILS -->
        <main ref="detailPaneRef" class="pp-manual-content">
          <!-- CHAPTER 0: WELCOME, WHO IT'S FOR & CORE ROLES -->
          <section
            v-if="activeSection === 'sec-overview'"
            id="sec-overview"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-compass" color="primary" size="26px" />
              <span>{{ overviewCopy.chapterTitle }}</span>
            </h2>

            <!-- What the system is -->
            <div id="sub-what" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-shopping-bag" color="primary" size="20px" />
                <span>{{ overviewCopy.whatIs.heading }}</span>
              </div>
              <p
                v-for="(para, pIdx) in overviewCopy.whatIs.paragraphs"
                :key="pIdx"
                class="pp-manual-text"
                :class="pIdx === overviewCopy.whatIs.paragraphs.length - 1 ? 'q-ma-none' : 'q-mb-sm'"
              >
                <template v-for="(seg, sIdx) in para" :key="sIdx">
                  <strong v-if="seg.bold">{{ seg.text }}</strong>
                  <template v-else>{{ seg.text }}</template>
                </template>
              </p>
            </div>

            <!-- Who it's for -->
            <div id="sub-who" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-users-three" color="primary" size="20px" />
                <span>{{ overviewCopy.whoFor.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, iIdx) in overviewCopy.whoFor.items" :key="iIdx">
                  <template v-for="(seg, sIdx) in item" :key="sIdx">
                    <strong v-if="seg.bold">{{ seg.text }}</strong>
                    <template v-else>{{ seg.text }}</template>
                  </template>
                </li>
              </ul>
            </div>

            <!-- Core Roles -->
            <div id="sub-roles" class="q-mb-lg pp-subtopic">
              <div class="pp-section-heading">{{ overviewCopy.rolesHeading }}</div>
              <div class="row q-col-gutter-md">
                <div v-for="role in overviewCopy.coreRoles" :key="role.title" class="col-12 col-sm-6">
                  <div class="pp-box full-height" :class="role.boxClass">
                    <div class="pp-box-heading">
                      <q-icon :name="role.icon" :color="role.iconColor" size="20px" />
                      <span>{{ role.title }}</span>
                    </div>
                    <div class="pp-role-subtitle q-mb-sm">{{ role.subtitle }}</div>
                    <ul class="pp-manual-list pp-manual-subtext">
                      <li v-for="point in role.points" :key="point">{{ point }}</li>
                    </ul>
                  </div>
                </div>
              </div>
            </div>

            <!-- Big Picture 6 Steps -->
            <div id="sub-steps" class="pp-subtopic">
              <div class="pp-section-heading">{{ overviewCopy.stepsHeading }}</div>
              <div class="row q-col-gutter-md">
                <div v-for="step in overviewCopy.lifecycleSteps" :key="step.num" class="col-12 col-sm-6">
                  <div class="pp-box pp-box-grey full-height">
                    <div class="row items-center q-gutter-x-sm q-mb-xs">
                      <span class="pp-step-num">{{ step.num }}</span>
                      <span class="pp-box-heading-inline">{{ step.title }}</span>
                    </div>
                    <div class="pp-manual-subtext">{{ step.desc }}</div>
                  </div>
                </div>
              </div>
            </div>
          </section>

          <!-- CHAPTER 1: STEP 1 — CREATING A REQUEST -->
          <section
            v-if="activeSection === 'sec-request'"
            id="sec-request"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-paper-plane-tilt" color="primary" size="26px" />
              <span>{{ requestCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="requestCopy.intro" />
            </p>

            <!-- 1.1 Customer Creates a Request -->
            <div id="sub-req-customer" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-user" color="positive" size="20px" />
                <span>{{ requestCopy.subCustomer.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in requestCopy.subCustomer.steps" :key="idx">
                  <RichText :segments="step.segments" />
                  <ul v-if="step.children?.length" class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li v-for="(child, cIdx) in step.children" :key="cIdx">
                      <RichText :segments="child" />
                    </li>
                  </ul>
                </li>
              </ol>
            </div>

            <!-- 1.2 App Tenant Creates on Behalf of Customer -->
            <div id="sub-req-tenant" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-buildings" color="primary" size="20px" />
                <span>{{ requestCopy.subTenant.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="requestCopy.subTenant.intro" />
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in requestCopy.subTenant.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 1.3 Bulk Import Using Excel -->
            <div id="sub-req-excel" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-file-xls" color="primary" size="20px" />
                <span>{{ requestCopy.subExcel.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="requestCopy.subExcel.intro" />
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in requestCopy.subExcel.steps" :key="idx">
                  <RichText :segments="step.segments" />
                  <ul v-if="step.children?.length" class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li v-for="(child, cIdx) in step.children" :key="cIdx">
                      <RichText :segments="child" />
                    </li>
                  </ul>
                </li>
              </ol>
            </div>

            <!-- 1.4 What Happens After Submitting? -->
            <div id="sub-req-next" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-arrow-right" color="warning" size="20px" />
                <span>{{ requestCopy.subNext.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in requestCopy.subNext.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 2: STEP 2 — ITEM DETAILS, ASSIGN SUPPLIER & CART -->
          <section
            v-if="activeSection === 'sec-enrich-cart'"
            id="sec-enrich-cart"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-shopping-cart-simple" color="primary" size="26px" />
              <span>{{ enrichCartCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="enrichCartCopy.intro" />
            </p>

            <!-- 2.1 Check Links & Notes -->
            <div id="sub-ec-review" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-magnifying-glass" color="primary" size="20px" />
                <span>{{ enrichCartCopy.subReview.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in enrichCartCopy.subReview.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 2.2 Update Name, Image, Price & Currency -->
            <div id="sub-ec-details" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-pencil-simple" color="primary" size="20px" />
                <span>{{ enrichCartCopy.subDetails.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in enrichCartCopy.subDetails.steps" :key="idx">
                  <RichText :segments="step.segments" />
                  <ul v-if="step.children?.length" class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li v-for="(child, cIdx) in step.children" :key="cIdx">
                      <RichText :segments="child" />
                    </li>
                  </ul>
                </li>
              </ol>
            </div>

            <!-- 2.3 Assign a Supplier -->
            <div id="sub-ec-supplier" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-user-check" color="warning" size="20px" />
                <span>{{ enrichCartCopy.subSupplier.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in enrichCartCopy.subSupplier.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 2.4 Mark as Added to Cart -->
            <div id="sub-ec-cart" class="pp-box pp-box-green pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-shopping-cart" color="positive" size="20px" />
                <span>{{ enrichCartCopy.subCart.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="enrichCartCopy.subCart.intro" />
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in enrichCartCopy.subCart.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
              <p class="pp-manual-subtext q-mt-sm q-mb-none">
                <RichText :segments="enrichCartCopy.subCart.note" />
              </p>
            </div>
          </section>

          <!-- CHAPTER 3: STEP 3 — PLACING THE ORDER -->
          <section
            v-if="activeSection === 'sec-place-order'"
            id="sec-place-order"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-check-circle" color="primary" size="26px" />
              <span>{{ placeOrderCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="placeOrderCopy.intro" />
            </p>

            <!-- 3.1 Supplier Marks Ordered -->
            <div id="sub-po-supplier" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-shopping-bag-open" color="warning" size="20px" />
                <span>{{ placeOrderCopy.subSupplier.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in placeOrderCopy.subSupplier.steps" :key="idx">
                  <RichText :segments="step.segments" />
                  <ul v-if="step.children?.length" class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li v-for="(child, cIdx) in step.children" :key="cIdx">
                      <RichText :segments="child" />
                    </li>
                  </ul>
                </li>
              </ol>
            </div>

            <!-- 3.2 App Tenant Marks Ordered on Behalf -->
            <div id="sub-po-tenant" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-buildings" color="primary" size="20px" />
                <span>{{ placeOrderCopy.subTenant.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="placeOrderCopy.subTenant.intro" />
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in placeOrderCopy.subTenant.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 3.3 Partial Orders & Split Batches -->
            <div id="sub-po-split" class="pp-box pp-box-grey pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-git-branch" color="primary" size="20px" />
                <span>{{ placeOrderCopy.subSplit.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="placeOrderCopy.subSplit.intro" />
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in placeOrderCopy.subSplit.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 4: STEP 4 — CREATING STORE AP BILLS -->
          <section
            v-if="activeSection === 'sec-store-ap-guide'"
            id="sec-store-ap-guide"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-receipt" color="primary" size="26px" />
              <span>{{ storeApCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="storeApCopy.intro" />
            </p>

            <!-- 4.1 What Is a Store AP Bill? -->
            <div id="sub-ap-what" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-currency-gbp" color="primary" size="20px" />
                <span>{{ storeApCopy.subWhat.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in storeApCopy.subWhat.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 4.2 Which Items Can Be Added? (Status & Requirements) -->
            <div id="sub-ap-status" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-check-square" color="positive" size="20px" />
                <span>{{ storeApCopy.subStatus.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="storeApCopy.subStatus.intro" />
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in storeApCopy.subStatus.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 4.3 Order ID Grouping & How to Add Shipping / Other Charges -->
            <div id="sub-ap-how" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-stack" color="primary" size="20px" />
                <span>{{ storeApCopy.subHow.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in storeApCopy.subHow.steps" :key="idx">
                  <RichText :segments="step.segments" />
                  <ul v-if="step.children?.length" class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li v-for="(child, cIdx) in step.children" :key="cIdx">
                      <RichText :segments="child" />
                    </li>
                  </ul>
                </li>
              </ol>
            </div>

            <!-- 4.4 Updating Drafts & Handling Refunds -->
            <div id="sub-ap-update" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-arrows-clockwise" color="warning" size="20px" />
                <span>{{ storeApCopy.subUpdate.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in storeApCopy.subUpdate.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 9: ORDER LINES & BATCHES -->
          <section
            v-if="activeSection === 'sec-orders'"
            id="sec-orders"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-list-checks" color="primary" size="26px" />
              <span>{{ ordersCopy.chapterTitle }}</span>
            </h2>

            <div id="sub-qty" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">{{ ordersCopy.subQty.heading }}</div>
              <p class="pp-manual-text q-mb-md">
                <RichText :segments="ordersCopy.subQty.intro" />
              </p>
              <div class="row q-col-gutter-sm q-mb-md">
                <div v-for="badge in ordersCopy.subQty.stageBadges" :key="badge.label" class="col-12 col-sm-6">
                  <div class="row items-start no-wrap q-gutter-x-sm pp-badge-box">
                    <q-badge :color="badge.color" :outline="badge.outline" class="q-mt-xs flex-shrink-0">
                      {{ badge.label }}
                    </q-badge>
                    <div class="pp-manual-subtext">{{ badge.desc }}</div>
                  </div>
                </div>
              </div>
              <div class="pp-box pp-box-blue">
                <div class="pp-manual-subtext">
                  <RichText :segments="ordersCopy.subQty.tip" />
                </div>
              </div>
            </div>

            <div id="sub-edit" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">{{ ordersCopy.subEdit.heading }}</div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in ordersCopy.subEdit.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <div id="sub-cancel" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">{{ ordersCopy.subCancel.heading }}</div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in ordersCopy.subCancel.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 5: STEP 5 — RECEIVING BOXES & STORE PROBLEMS -->
          <section
            v-if="activeSection === 'sec-uk'"
            id="sec-uk"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-package" color="primary" size="26px" />
              <span>{{ ukCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="ukCopy.intro" />
            </p>

            <!-- 5.1 Checking Incoming Boxes -->
            <div id="sub-uk-parcels" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-check-square" color="positive" size="20px" />
                <span>{{ ukCopy.subParcels.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in ukCopy.subParcels.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 5.2 Damaged, Wrong, Missing or Lost -->
            <div id="sub-uk-issues" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-warning-circle" color="warning" size="20px" />
                <span>{{ ukCopy.subIssues.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in ukCopy.subIssues.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 5.3 Supplier <-> Store Communication -->
            <div id="sub-uk-comm" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-chat-circle-dots" color="primary" size="20px" />
                <span>{{ ukCopy.subComm.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in ukCopy.subComm.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 5.4 App Tenant Resolves Problems -->
            <div id="sub-uk-resolve" class="pp-box pp-box-blue pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-wrench" color="primary" size="20px" />
                <span>{{ ukCopy.subResolve.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in ukCopy.subResolve.steps" :key="idx">
                  <RichText :segments="step.segments" />
                  <ul v-if="step.children?.length" class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li v-for="(child, cIdx) in step.children" :key="cIdx">
                      <RichText :segments="child" />
                    </li>
                  </ul>
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER 6: STEP 6 — CARGO FLIGHTS, SHIPMENTS & CARGO BILLS -->
          <section
            v-if="activeSection === 'sec-cargo'"
            id="sec-cargo"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-airplane-takeoff" color="primary" size="26px" />
              <span>{{ cargoCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="cargoCopy.intro" />
            </p>

            <!-- 6.1 Which Items Can Fly? -->
            <div id="sub-flight-ready" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-check-circle" color="positive" size="20px" />
                <span>{{ cargoCopy.subReady.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in cargoCopy.subReady.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 6.2 Create Shipment & Add Items -->
            <div id="sub-flight-create" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-airplane-in-flight" color="primary" size="20px" />
                <span>{{ cargoCopy.subCreate.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in cargoCopy.subCreate.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 6.3 Airport Check-In & BD Arrival -->
            <div id="sub-flight-track" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-package" color="primary" size="20px" />
                <span>{{ cargoCopy.subTrack.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="cargoCopy.subTrack.intro" />
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in cargoCopy.subTrack.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 6.4 Weight, Cargo AP Bill & Claims -->
            <div id="sub-flight-bill" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-scales" color="warning" size="20px" />
                <span>{{ cargoCopy.subBill.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in cargoCopy.subBill.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER 7: STEP 7 — LOCAL WAREHOUSE & CUSTOMER BUNDLES -->
          <section
            v-if="activeSection === 'sec-bd-bundle'"
            id="sec-bd-bundle"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-package" color="primary" size="26px" />
              <span>{{ bdBundleCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="bdBundleCopy.intro" />
            </p>

            <!-- 7.1 Packing Arrived Items -->
            <div id="sub-bd-pack" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-cube" color="positive" size="20px" />
                <span>{{ bdBundleCopy.subPack.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in bdBundleCopy.subPack.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 7.2 Weighing the Bundle -->
            <div id="sub-bd-weigh" class="pp-box pp-box-blue pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-scales" color="primary" size="20px" />
                <span>{{ bdBundleCopy.subWeigh.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in bdBundleCopy.subWeigh.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER 8: STEP 8 — CUSTOMER AR BILLS, PAYMENT & DELIVERY -->
          <section
            v-if="activeSection === 'sec-billing'"
            id="sec-billing"
            class="pp-manual-section"
            :class="{ 'locale-bn': lang === 'bn' }"
          >
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-receipt" color="primary" size="26px" />
              <span>{{ billingCopy.chapterTitle }}</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              <RichText :segments="billingCopy.intro" />
            </p>

            <!-- 8.1 Store AR Bills -->
            <div id="sub-ar-store" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-file-text" color="primary" size="20px" />
                <span>{{ billingCopy.subStore.heading }}</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in billingCopy.subStore.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 8.2 Shipping, Tax & Split Shipments -->
            <div id="sub-ar-extras" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-split-horizontal" color="warning" size="20px" />
                <span>{{ billingCopy.subExtras.heading }}</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                <RichText :segments="billingCopy.subExtras.intro" />
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li v-for="(item, idx) in billingCopy.subExtras.items" :key="idx">
                  <RichText :segments="item" />
                </li>
              </ul>
            </div>

            <!-- 8.3 Bundle Cargo AR Bill -->
            <div id="sub-ar-cargo" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-airplane-landing" color="primary" size="20px" />
                <span>{{ billingCopy.subCargo.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in billingCopy.subCargo.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>

            <!-- 8.4 Payment & Final Handover -->
            <div id="sub-ar-handover" class="pp-box pp-box-green pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-hand-coins" color="positive" size="20px" />
                <span>{{ billingCopy.subHandover.heading }}</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li v-for="(step, idx) in billingCopy.subHandover.steps" :key="idx">
                  <RichText :segments="step.segments" />
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER FOOTER NAVIGATION (PREVIOUS / NEXT) -->
          <div class="pp-chapter-footer row items-center justify-between q-gutter-sm q-mt-xl q-pt-md q-pb-md">
            <div>
              <TfBtn
                v-if="prevSection"
                variant="secondary"
                size="md"
                icon="ph ph-arrow-left"
                :class="{ 'locale-bn': lang === 'bn' }"
                :label="`${lang === 'bn' ? 'পূর্ববর্তী' : 'Previous'}: ${prevSection.label}`"
                @click="selectSection(prevSection.id)"
              />
            </div>
            <div>
              <TfBtn
                v-if="nextSection"
                variant="primary"
                size="md"
                icon-right="ph ph-arrow-right"
                :class="{ 'locale-bn': lang === 'bn' }"
                :label="`${lang === 'bn' ? 'পরবর্তী' : 'Next'}: ${nextSection.label}`"
                @click="selectSection(nextSection.id)"
              />
            </div>
          </div>
        </main>
      </div>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { QBadge, QIcon } from 'quasar';
import { computed, h, nextTick, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSegmented, { type TfSegmentedOption } from 'src/components/ui/TfSegmented.vue';
import {
  MANUAL_BD_BUNDLE_COPY,
  MANUAL_BILLING_COPY,
  MANUAL_CARGO_COPY,
  MANUAL_ENRICH_CART_COPY,
  MANUAL_ORDERS_COPY,
  MANUAL_OVERVIEW_COPY,
  MANUAL_PLACE_ORDER_COPY,
  MANUAL_REQUEST_COPY,
  MANUAL_STORE_AP_COPY,
  MANUAL_UK_COPY,
  type ManualLang,
  type ManualSubtopic,
  type RichTextSegment,
} from './proxyPurchaseManualCopy';

interface ManualSection {
  id: string;
  label: string;
  icon: string;
  subtopics: ManualSubtopic[];
}

const RichText = (props: { segments: RichTextSegment[] }) =>
  props.segments.map((seg) =>
    seg.badge
      ? h(QBadge, { color: 'negative', label: seg.badge })
      : seg.icon
        ? h(QIcon, { name: seg.icon, size: '16px' })
        : seg.bold
          ? h('strong', seg.text)
          : seg.italic
            ? h('em', seg.text)
            : seg.code
              ? h('code', seg.text)
              : seg.text
  );

const lang = ref<ManualLang>('en');
const langOptions: TfSegmentedOption[] = [
  { label: 'ENG', value: 'en' },
  { label: 'বাংলা', value: 'bn' },
];
const overviewCopy = computed(() => MANUAL_OVERVIEW_COPY[lang.value]);
const requestCopy = computed(() => MANUAL_REQUEST_COPY[lang.value]);
const enrichCartCopy = computed(() => MANUAL_ENRICH_CART_COPY[lang.value]);
const placeOrderCopy = computed(() => MANUAL_PLACE_ORDER_COPY[lang.value]);
const storeApCopy = computed(() => MANUAL_STORE_AP_COPY[lang.value]);
const ukCopy = computed(() => MANUAL_UK_COPY[lang.value]);
const cargoCopy = computed(() => MANUAL_CARGO_COPY[lang.value]);
const bdBundleCopy = computed(() => MANUAL_BD_BUNDLE_COPY[lang.value]);
const billingCopy = computed(() => MANUAL_BILLING_COPY[lang.value]);
const ordersCopy = computed(() => MANUAL_ORDERS_COPY[lang.value]);

const activeSection = ref('sec-overview');
const activeSubtopic = ref('sub-what');
const detailPaneRef = ref<HTMLElement | null>(null);

const tocSections = computed<ManualSection[]>(() => [
  {
    id: 'sec-overview',
    label: overviewCopy.value.tocLabel,
    icon: 'ph ph-compass',
    subtopics: overviewCopy.value.subtopics,
  },
  {
    id: 'sec-request',
    label: requestCopy.value.tocLabel,
    icon: 'ph ph-paper-plane-tilt',
    subtopics: requestCopy.value.subtopics,
  },
  {
    id: 'sec-enrich-cart',
    label: enrichCartCopy.value.tocLabel,
    icon: 'ph ph-shopping-cart-simple',
    subtopics: enrichCartCopy.value.subtopics,
  },
  {
    id: 'sec-place-order',
    label: placeOrderCopy.value.tocLabel,
    icon: 'ph ph-check-circle',
    subtopics: placeOrderCopy.value.subtopics,
  },
  {
    id: 'sec-store-ap-guide',
    label: storeApCopy.value.tocLabel,
    icon: 'ph ph-receipt',
    subtopics: storeApCopy.value.subtopics,
  },
  {
    id: 'sec-uk',
    label: ukCopy.value.tocLabel,
    icon: 'ph ph-package',
    subtopics: ukCopy.value.subtopics,
  },
  {
    id: 'sec-cargo',
    label: cargoCopy.value.tocLabel,
    icon: 'ph ph-airplane-takeoff',
    subtopics: cargoCopy.value.subtopics,
  },
  {
    id: 'sec-bd-bundle',
    label: bdBundleCopy.value.tocLabel,
    icon: 'ph ph-package',
    subtopics: bdBundleCopy.value.subtopics,
  },
  {
    id: 'sec-billing',
    label: billingCopy.value.tocLabel,
    icon: 'ph ph-receipt',
    subtopics: billingCopy.value.subtopics,
  },
  {
    id: 'sec-orders',
    label: ordersCopy.value.tocLabel,
    icon: 'ph ph-list-checks',
    subtopics: ordersCopy.value.subtopics,
  },
]);

const currentSectionIndex = computed(() => tocSections.value.findIndex((s) => s.id === activeSection.value));
const prevSection = computed(() =>
  currentSectionIndex.value > 0 ? tocSections.value[currentSectionIndex.value - 1] : null
);
const nextSection = computed(() =>
  currentSectionIndex.value >= 0 && currentSectionIndex.value < tocSections.value.length - 1
    ? tocSections.value[currentSectionIndex.value + 1]
    : null
);

const route = useRoute();
const router = useRouter();

const syncUrlQuery = (sectionId: string, subtopicId: string) => {
  void router.replace({
    query: {
      ...route.query,
      section: sectionId,
      topic: subtopicId || undefined,
    },
  });
};

const scrollDetailToTop = () => {
  if (detailPaneRef.value && detailPaneRef.value.scrollHeight > detailPaneRef.value.clientHeight) {
    detailPaneRef.value.scrollTo({ top: 0, behavior: 'smooth' });
  } else {
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }
};

const scrollToSubtopicEl = (subtopicId: string) => {
  const el = document.getElementById(subtopicId);
  if (el) {
    el.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }
};

const selectSection = (id: string) => {
  activeSection.value = id;
  const sec = tocSections.value.find((s) => s.id === id);
  const firstSubtopic = sec?.subtopics[0]?.id ?? '';
  activeSubtopic.value = firstSubtopic;
  syncUrlQuery(id, firstSubtopic);
  void nextTick(() => {
    scrollDetailToTop();
  });
};

const selectSubtopic = (sectionId: string, subtopicId: string) => {
  activeSection.value = sectionId;
  activeSubtopic.value = subtopicId;
  syncUrlQuery(sectionId, subtopicId);
  void nextTick(() => {
    scrollToSubtopicEl(subtopicId);
  });
};

onMounted(() => {
  const rawSection = typeof route.query.section === 'string' ? route.query.section : '';
  const rawTopic = typeof route.query.topic === 'string' ? route.query.topic : '';
  const matchedSection = tocSections.value.find((s) => s.id === rawSection);

  if (matchedSection) {
    activeSection.value = matchedSection.id;
    const matchedTopic = matchedSection.subtopics.find((t) => t.id === rawTopic);
    activeSubtopic.value = matchedTopic ? matchedTopic.id : matchedSection.subtopics[0]?.id ?? '';
    if (matchedTopic) {
      void nextTick(() => {
        scrollToSubtopicEl(matchedTopic.id);
      });
    }
  } else if (rawTopic) {
    const parentByTopic = tocSections.value.find((s) => s.subtopics.some((t) => t.id === rawTopic));
    if (parentByTopic) {
      activeSection.value = parentByTopic.id;
      activeSubtopic.value = rawTopic;
      void nextTick(() => {
        scrollToSubtopicEl(rawTopic);
      });
    }
  }
});

</script>

<style scoped>
.pp-manual-page {
  height: calc(100vh - 52px);
  display: flex;
  flex-direction: column;
  overflow: hidden;
}

.pp-manual-container {
  width: 100%;
  height: 100%;
  display: flex;
  flex-direction: column;
  min-height: 0;
}

.pp-manual-header,
.pp-manual-sep {
  flex-shrink: 0;
}

.pp-manual-body {
  flex: 1;
  min-height: 0;
  display: flex;
  gap: 20px;
  align-items: stretch;
}

.pp-manual-toc {
  flex: 0 0 240px;
  width: 240px;
  height: 100%;
  overflow-y: auto;
  padding-right: 4px;
}

.pp-manual-content {
  flex: 1;
  min-width: 0;
  height: 100%;
  overflow-y: auto;
  padding-right: 8px;
}

.pp-manual-nav-box {
  padding: 12px;
  border-radius: 10px;
  background: var(--tf-neutral-canvas);
  border: 1px solid var(--tf-neutral-border);
}

.pp-manual-nav-title {
  font-size: 0.78rem;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.06em;
  color: var(--tf-neutral-muted);
  padding: 4px 8px 8px;
}

.pp-nav-item {
  width: 100%;
  display: flex;
  align-items: flex-start;
  gap: 8px;
  padding: 8px 10px;
  border: none;
  border-radius: 8px;
  background: transparent;
  color: var(--tf-neutral-ink);
  font-size: 0.9rem;
  font-weight: 600;
  line-height: 1.35;
  text-align: left;
  white-space: normal;
  word-break: break-word;
  cursor: pointer;
  transition: background-color 0.15s ease, color 0.15s ease;
}

.pp-nav-item :deep(.q-icon) {
  margin-top: 2px;
}

.pp-nav-label {
  flex: 1;
  min-width: 0;
}

.pp-nav-item:hover {
  background: var(--tf-hover-bg);
}

.pp-nav-item.is-active {
  background: var(--tf-theme-primary-soft);
  color: var(--tf-theme-primary);
}

.pp-nav-sublist {
  display: flex;
  flex-direction: column;
  gap: 2px;
  padding: 3px 0 6px 24px;
}

.pp-nav-subitem {
  width: 100%;
  text-align: left;
  padding: 5px 8px;
  border: none;
  border-radius: 6px;
  background: transparent;
  color: var(--tf-neutral-muted);
  font-size: 0.84rem;
  line-height: 1.35;
  white-space: normal;
  word-break: break-word;
  cursor: pointer;
  transition: background-color 0.15s ease, color 0.15s ease;
}

.pp-nav-subitem:hover {
  background: var(--tf-hover-bg);
  color: var(--tf-neutral-ink);
}

.pp-nav-subitem.is-active {
  color: var(--tf-theme-primary);
  font-weight: 600;
}

.pp-manual-section {
  scroll-margin-top: 20px;
}

.pp-subtopic {
  scroll-margin-top: 20px;
}

.pp-chapter-title {
  display: flex;
  align-items: center;
  gap: 10px;
  margin: 0 0 20px;
  font-size: 1.45rem;
  font-weight: 700;
  line-height: 1.3;
  color: var(--tf-neutral-ink);
}

.pp-section-heading {
  font-size: 1.15rem;
  font-weight: 700;
  margin-bottom: 12px;
  color: var(--tf-neutral-ink);
}

.pp-manual-text {
  font-size: 1.02rem;
  line-height: 1.7;
  color: var(--tf-neutral-ink);
}

.pp-manual-subtext {
  font-size: 0.95rem;
  line-height: 1.65;
  color: var(--tf-neutral-ink);
}

.pp-role-subtitle {
  font-size: 0.94rem;
  line-height: 1.5;
  color: var(--tf-neutral-muted);
}

.pp-box {
  padding: 16px 20px;
  border-radius: 10px;
  border: 1px solid var(--tf-neutral-border);
}

.pp-box-grey {
  background: var(--tf-neutral-canvas);
}

.pp-box-blue {
  background: color-mix(in srgb, var(--tf-info, #0284c7) 8%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tf-info, #0284c7) 28%, var(--tf-neutral-border));
}

.pp-box-green {
  background: color-mix(in srgb, var(--tf-success, #16a34a) 8%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tf-success, #16a34a) 28%, var(--tf-neutral-border));
}

.pp-box-amber {
  background: color-mix(in srgb, var(--tf-warning, #d97706) 9%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tf-warning, #d97706) 30%, var(--tf-neutral-border));
}

.pp-box-heading {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 1.08rem;
  font-weight: 700;
  margin-bottom: 10px;
  color: var(--tf-neutral-ink);
}

.pp-box-heading-inline {
  font-size: 1.04rem;
  font-weight: 700;
  color: var(--tf-neutral-ink);
}

.pp-step-num {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 26px;
  height: 26px;
  border-radius: 999px;
  background: var(--tf-theme-primary);
  color: var(--tf-theme-on-primary, #ffffff);
  font-size: 0.85rem;
  font-weight: 700;
  flex-shrink: 0;
}

.pp-badge-box {
  padding: 10px 12px;
  border-radius: 8px;
  background: var(--tf-neutral-surface);
  border: 1px solid var(--tf-neutral-border);
}

.pp-manual-list {
  margin: 0;
  padding-left: 22px;
}

.pp-manual-list li + li {
  margin-top: 8px;
}

.pp-chapter-footer {
  border-top: 1px solid var(--tf-neutral-border);
}

@media (max-width: 1023px) {
  .pp-manual-page {
    height: auto;
    overflow: visible;
  }

  .pp-manual-container {
    height: auto;
  }

  .pp-manual-body {
    flex-direction: column;
  }

  .pp-manual-toc,
  .pp-manual-content {
    flex: none;
    width: 100%;
    height: auto;
    overflow-y: visible;
    padding-right: 0;
  }
}
</style>
