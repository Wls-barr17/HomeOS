package com.homeos.homeos.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.homeos.homeos.domain.HomeModule
import com.homeos.homeos.domain.HomeRecord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Exercises local account and CRUD storage inside the isolated instrumentation-test package. */
@RunWith(AndroidJUnit4::class)
class LocalHomeRepositoryTest {
    @Test
    fun registrationLoginAndModuleDataArePersistedAndSeparatedByUser() {
        val appContext = InstrumentationRegistry.getInstrumentation().targetContext
        val isolatedDatabase = "homeos_test_${System.nanoTime()}.db"
        val repository = HomeDatabase(appContext, isolatedDatabase)
        try {
            val account = repository.register("Ana Test", "ana-${System.nanoTime()}@homeos.local", "ClaveSegura2026".toCharArray()).getOrThrow()
            assertNotNull(repository.signIn(account.email, "ClaveSegura2026".toCharArray()).getOrThrow())
            assertTrue(repository.signIn(account.email, "incorrecta".toCharArray()).isFailure)

            HomeModule.entries.forEachIndexed { index, module ->
                repository.saveRecord(
                    account.id,
                    HomeRecord(module = module, title = "Registro ${index + 1}", details = "Prueba local"),
                )
                assertEquals(1, repository.records(account.id, module).size)
            }

            repository.saveRecord(account.id, HomeRecord(module = HomeModule.FINANCE, title = "Sueldo", details = "", amountMinor = 500_000, kind = "income"))
            repository.saveRecord(account.id, HomeRecord(module = HomeModule.FINANCE, title = "Servicios", details = "", amountMinor = 120_000, kind = "expense"))
            repository.saveRecord(account.id, HomeRecord(module = HomeModule.FINANCE, title = "Ahorro", details = "", amountMinor = 80_000, kind = "saving"))
            repository.saveRecord(account.id, HomeRecord(module = HomeModule.FINANCE, title = "Gasto evitado", details = "", amountMinor = 30_000, kind = "avoided"))
            assertEquals(500_000, repository.financeSummary(account.id).incomeMinor)
            assertEquals(120_000, repository.financeSummary(account.id).expensesMinor)
            assertEquals(80_000, repository.financeSummary(account.id).savingsMinor)
            assertEquals(30_000, repository.financeSummary(account.id).avoidedMinor)

            val other = repository.register("Luis Test", "luis-${System.nanoTime()}@homeos.local", "OtraClave2026".toCharArray()).getOrThrow()
            assertFalse(repository.records(other.id, HomeModule.TASKS).isNotEmpty())
        } finally {
            repository.close()
            appContext.deleteDatabase(isolatedDatabase)
        }
    }
}
